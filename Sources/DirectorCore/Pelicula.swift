import Foundation

final class Canal {
    var d = DatosSprite()
    var marioneta = false
    var visible = true
    var pasoBucle = 0
}

/// Ventana secundaria («Movie In A Window»).
final class Ventana {
    let nombre: String
    var rect = Rect()
    var fichero = ""
    var pelicula: Pelicula?
    var abierta = false
    init(_ n: String) { nombre = n }
}

/// Una película en ejecución: reparto, partitura, canales y búfer propio.
final class Pelicula {
    let nombre: String
    unowned let j: Reproductor
    let archivo: ArchivoRIFX
    let w: Int, h: Int, fondo: UInt8, tempoInicial: Int
    private(set) var reparto: [Int: Miembro] = [:]
    private var porNombre: [String: Miembro] = [:]
    private var sonidosPorNombre: [String: Miembro] = [:]
    private var guiones: [Int: Guion] = [:]
    private var globales: [Guion] = []
    private(set) var etiquetas: [(cuadro: Int, nombre: String)] = []
    let partitura: Partitura
    var canales: [Canal]
    var bufer: [UInt8]
    var actual = 1
    var salto: Int?
    var clickOn = 0
    var tempo: Double
    var proximo = 0.0
    var esperaSonido = 0, esperaClic = false
    var arrastre: (canal: Int, dx: Int, dy: Int)?
    weak var ventana: Ventana?

    init?(nombre: String, datos: [UInt8], base: Int = 0, j: Reproductor) {
        guard let a = ArchivoRIFX(datos, base: base), let sc = a.ultimo("VWSC"), let cf = a.ultimo("VWCF") else { return nil }
        self.nombre = nombre; self.j = j; archivo = a
        h = max(1, cf.i16(8) - cf.i16(4)); w = max(1, cf.i16(10) - cf.i16(6))
        fondo = UInt8(cf.u16(26) & 255)
        tempoInicial = max(1, cf.u16(54)); tempo = Double(tempoInicial)
        partitura = Partitura(sc)
        canales = (0..<48).map { _ in Canal() }
        bufer = [UInt8](repeating: fondo, count: w * h)
        let primero = cf.u16(12)
        if let cas = a.ultimo("CAS*") {
            for i in 0..<cas.count / 4 where cas.u32(4 * i) != 0 {
                let m = Miembro(num: i + primero, resID: cas.u32(4 * i), archivo: a)
                reparto[m.num] = m
            }
        }
        for n in reparto.keys.sorted() {
            let m = reparto[n]!, k = m.nombre.lowercased()
            if k.isEmpty { continue }
            if porNombre[k] == nil { porNombre[k] = m }
            if m.tipo == .sonido, sonidosPorNombre[k] == nil { sonidosPorNombre[k] = m }
        }
        if let ln = a.ultimo("Lnam") {
            let N = Guion.leerNombres(ln)
            for i in a.todos("Lscr") { let g = Guion(a.chunk(i), nombres: N); guiones[g.miembro] = g }
        }
        for n in guiones.keys.sorted() where reparto[n]?.tipo == .guion && reparto[n]!.esp.u16(0) == 3 { globales.append(guiones[n]!) }
        if let l = a.ultimo("VWLB") {
            // Tabla (fotograma, desplazamiento) con una entrada final, y después los textos.
            let n = l.u16(0), textos = 2 + 4 * (n + 1)
            for i in 0..<n {
                let a = l.u16(4 + 4 * i), b = l.u16(8 + 4 * i)
                etiquetas.append((l.u16(2 + 4 * i), l.text(textos + a, b - a)))
            }
        }
    }

    func miembro(_ v: Valor) -> Miembro? {
        switch v {
        case .texto(let s): return porNombre[s.lowercased()] ?? Int(s).flatMap { reparto[$0] }
        case .miembro(let n, _): return reparto[n]
        default: return reparto[v.entero]
        }
    }
    func sonido(_ v: Valor) -> Miembro? {
        if case .texto(let s) = v { return sonidosPorNombre[s.lowercased()] }
        return reparto[v.entero].flatMap { $0.tipo == .sonido ? $0 : nil }
    }
    func guion(_ v: Valor) -> Guion? { miembro(v).flatMap { guiones[$0.num] } }
    func guion(_ n: Int) -> Guion? { reparto[n]?.guionAnulado == true ? nil : guiones[n] }
    func manejadorGlobal(_ n: String) -> Manejador? {
        for g in globales { if let m = g.porNombre[n] { return m } }
        return nil
    }
    func cuadro(_ v: Valor) -> Int? {
        if case .texto(let s) = v {
            if let e = etiquetas.first(where: { $0.nombre.lowercased() == s.lowercased() }) { return e.cuadro }
            return Int(s)
        }
        return v.entero
    }
    func marcador(_ n: Int) -> Int {
        let orden = etiquetas.map(\.cuadro).sorted()
        let i = (orden.lastIndex { $0 <= actual } ?? -1) + n
        return orden.isEmpty ? actual : orden[max(0, min(orden.count - 1, i))]
    }
    var datosCuadro: Cuadro { partitura.cuadros.indices.contains(actual - 1) ? partitura.cuadros[actual - 1] : Cuadro() }

    // MARK: Canales

    func canal(_ n: Int) -> Canal? { n >= 1 && n <= canales.count ? canales[n - 1] : nil }

    func cargarSprites() {
        let s = datosCuadro.sprites
        for (i, c) in canales.enumerated() {
            let antes = c.d.miembro
            let nuevo = i < s.count ? s[i] : DatosSprite()
            // El guion de un sprite siempre lo dicta la partitura, también en las marionetas.
            if c.marioneta { c.d.guion = nuevo.guion } else { c.d = nuevo }
            c.pasoBucle = c.d.miembro == antes ? c.pasoBucle + 1 : 0
        }
    }
    func rectDe(_ d: DatosSprite) -> Rect? {
        guard let m = reparto[d.miembro] else { return nil }
        switch m.tipo {
        case .bitmap, .filmLoop:
            let mw = m.rect.w, mh = m.rect.h
            let sw = d.estirado ? d.w : mw, sh = d.estirado ? d.h : mh
            let rx = mw > 0 ? m.regX * sw / mw : 0, ry = mh > 0 ? m.regY * sh / mh : 0
            return Rect(l: d.x - rx, t: d.y - ry, r: d.x - rx + sw, b: d.y - ry + sh)
        case .texto, .boton:
            return Rect(l: d.x, t: d.y, r: d.x + m.rect.w, b: d.y + max(m.rect.h, m.esp.u16(22)))
        default: return Rect(l: d.x, t: d.y, r: d.x + d.w, b: d.y + d.h)
        }
    }
    func rectSprite(_ n: Int) -> Rect? { canal(n).flatMap { rectDe($0.d) } }

    func leerSprite(_ n: Int, _ p: Int) -> Valor {
        guard let c = canal(n) else { return .int(0) }
        let r = { self.rectDe(c.d) ?? Rect() }
        switch p {
        case 2: return .int(c.d.bg)
        case 3: return .int(r().b)
        case 4: return .int(c.d.miembro)
        case 7: return .int(c.d.fg)
        case 8: return .int(r().h)
        case 10: return .int(c.d.tinta)
        case 11: return .int(r().l)
        case 13: return .int(c.d.x)
        case 14: return .int(c.d.y)
        case 18: return .bool(c.marioneta)
        case 19: return .int(r().r)
        case 23: return .int(r().t)
        case 25: return .bool(c.visible)
        case 27: return .int(r().w)
        case 30: return .bool(c.d.movible)
        default: j.aviso("leer propiedad de sprite \(p)"); return .int(0)
        }
    }
    func ponerSprite(_ n: Int, _ p: Int, _ v: Valor) {
        guard let c = canal(n) else { return }
        switch p {
        case 2: c.d.bg = v.entero & 255
        case 4: if c.d.miembro != v.entero { c.d.miembro = v.entero; c.pasoBucle = 0 }
        case 7: c.d.fg = v.entero & 255
        case 10: c.d.tinta = v.entero & 63
        case 13: c.d.x = v.entero
        case 14: c.d.y = v.entero
        case 18: c.marioneta = v.cierto
        case 25: c.visible = v.cierto
        case 30: c.d.movible = v.cierto
        default: j.aviso("poner propiedad de sprite \(p)")
        }
    }

    // MARK: Ratón y mensajes

    private func tocado(_ c: Canal, _ x: Int, _ y: Int) -> Bool {
        guard c.visible, c.d.miembro != 0, let r = rectDe(c.d), r.contiene(x, y) else { return false }
        if c.d.tinta == 8, let m = reparto[c.d.miembro]?.mapa, r.w > 0, r.h > 0 {
            return m.matte[(y - r.t) * m.h / r.h * m.w + (x - r.l) * m.w / r.w] == 1
        }
        return true
    }
    func encima(_ n: Int, _ x: Int, _ y: Int) -> Bool { canal(n).map { tocado($0, x, y) } ?? false }
    func activoEn(_ x: Int, _ y: Int) -> Int {
        for i in stride(from: canales.count, to: 0, by: -1) {
            let c = canales[i - 1]
            if (c.d.guion != 0 || guion(c.d.miembro) != nil || c.d.movible) && tocado(c, x, y) { return i }
        }
        return 0
    }
    func mensaje(_ n: String, sprite: Int = 0) {
        var cadena: [Guion?] = []
        if let c = canal(sprite) { cadena += [guion(c.d.guion), guion(c.d.miembro)] }
        cadena.append(guion(datosCuadro.guion))
        let antes = j.contexto; j.contexto = self; defer { j.contexto = antes }
        for g in cadena { if let m = g?.porNombre[n] { j.lingo.ejecutar(m, []); return } }
        if let m = manejadorGlobal(n) { j.lingo.ejecutar(m, []) }
    }
    func moverArrastrado() {
        guard let a = arrastre, let c = canal(a.canal) else { return }
        let (x, y) = j.raton(en: self)
        c.d.x = x - a.dx; c.d.y = y - a.dy
    }

    // MARK: Reproducción

    func iniciar(en n: Int) {
        actual = max(1, min(n, max(1, partitura.cuadros.count)))
        cargarSprites()
        mensaje("startmovie")
        entrar(salto ?? actual)
    }
    func entrar(_ n: Int) {
        salto = nil
        actual = max(1, min(n, max(1, partitura.cuadros.count)))
        cargarSprites()
        let c = datosCuadro
        esperaSonido = 0; esperaClic = false
        var retardo: Double?
        switch c.tempo {
        case 0: break
        case 1...120: tempo = Double(c.tempo); j.tempoMarioneta = nil
        case 128: esperaClic = true
        case 135: esperaSonido = 1
        case 134: esperaSonido = 2
        case 162...: retardo = Double(256 - c.tempo)
        default: break
        }
        if ventana == nil {
            j.sonidoPartitura(1, c.son1, self); j.sonidoPartitura(2, c.son2, self)
            if c.transicion != 0, let t = reparto[c.transicion], t.tipo == .transicion {
                let viejo = bufer
                dibujar()
                j.transicion(de: viejo, en: self, ms: t.esp.u16(4), bloque: max(1, t.esp.u8(1)))
            }
        }
        dibujar(); j.presentar()
        proximo = j.reloj.ahora + (retardo ?? 1 / (j.tempoMarioneta ?? tempo))
    }
    /// Avanza si toca; devuelve false si todavía hay que esperar.
    func avanzar() -> Bool {
        if let s = salto { entrar(s); return true }
        if j.reloj.ahora < proximo { return false }
        if esperaClic { return false }
        if esperaSonido != 0 && j.ocupado(esperaSonido) { return false }
        mensaje("exitframe")
        if j.cambioPendiente != nil || j.parar { return true }
        if let s = salto { entrar(s) } else if actual < partitura.cuadros.count { entrar(actual + 1) }
        else { proximo = j.reloj.ahora + 1 / tempo }
        return true
    }
}
