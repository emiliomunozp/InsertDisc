import Foundation
import Dispatch

public protocol Reloj: AnyObject { var ahora: Double { get }; func dormir(_ s: Double) }
public final class RelojReal: Reloj {
    let t0 = DispatchTime.now().uptimeNanoseconds   // en Windows, systemUptime solo avanza cada 15 ms
    public init() {}
    public var ahora: Double { Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e9 }
    public func dormir(_ s: Double) { if s > 0 { Thread.sleep(forTimeInterval: s) } }
}
/// Reloj simulado: las pruebas corren tan rápido como permita la CPU.
public final class RelojVirtual: Reloj {
    public private(set) var ahora = 0.0
    public init() {}
    public func dormir(_ s: Double) { ahora += max(s, 0) }
}

public protocol SalidaAudio: AnyObject {
    func tocar(_ canal: Int, _ s: Sonido)
    func parar(_ canal: Int)
    func volumen(_ canal: Int, _ v: Float)
}

public enum Evento { case baja(Int, Int), sube(Int, Int), tecla(String) }
public enum Cursor { case flecha, oculto, espera }

public final class Reproductor {
    // Conexiones con el exterior
    public var alPresentar: (([UInt8], Int, Int) -> Void)?
    public var alImprimir: (([UInt8], Int, Int) -> Void)?
    public var alCursor: ((Cursor) -> Void)?
    public var alPitar: (() -> Void)?
    public var alAvisar: ((String) -> Void)?
    public weak var audio: SalidaAudio?
    public let reloj: Reloj

    private let ficheros: [String: [URL]]
    private var juego: Juego?
    private let candado = NSLock()
    private var cola: [Evento] = []
    private var vivo = (x: 0, y: 0, boton: false, mayus: false, opcion: false)
    private var _parar = false
    public private(set) var avisos: [String: Int] = [:]

    private(set) var escena: Pelicula!
    var contexto: Pelicula!
    var ventanas: [Ventana] = []
    lazy var lingo = Interprete(self)
    var cambioPendiente: (Valor, String)?
    var tempoMarioneta: Double?
    var inicioTimer = 0
    private var tecla = ""
    private var ratonAbajo = false
    private var origenPulsado: Pelicula?
    private struct EstadoSonido { var fin = -1.0, marioneta = false, ultimo = 0, fundido: (Double, Double)? }
    private var sonidos = [EstadoSonido](repeating: EstadoSonido(), count: 9)
    var cacheTexto: [String: (Miembro, Mapa8)] = [:]

    public init(carpeta: URL, reloj: Reloj) {
        self.reloj = reloj
        var f: [String: [URL]] = [:], vistos = 0
        if let e = FileManager.default.enumerator(at: carpeta, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for case let u as URL in e {
                vistos += 1
                if vistos > 100_000 { break }   // el juego está suelto en una carpeta enorme
                let x = u.pathExtension.uppercased()
                if x == "DXR" || x == "DIR" { f[u.deletingPathExtension().lastPathComponent.uppercased(), default: []].append(u) }
            }
        }
        ficheros = f
    }
    /// Prepara un juego elegido por el usuario y arranca su primera película.
    public convenience init(juego: Juego, reloj: Reloj) { self.init(carpeta: juego.carpeta, reloj: reloj); self.juego = juego }
    @discardableResult
    public func arrancar() -> Bool { juego.map { cargar($0.nombre) } ?? false }

    // MARK: API pública (segura entre hilos)

    public var parar: Bool { candado.lock(); defer { candado.unlock() }; return _parar }
    public func detener() { candado.lock(); _parar = true; candado.unlock() }
    public func mover(_ x: Int, _ y: Int) { candado.lock(); vivo.x = x; vivo.y = y; candado.unlock() }
    public func modificadores(mayus: Bool, opcion: Bool) { candado.lock(); vivo.mayus = mayus; vivo.opcion = opcion; candado.unlock() }
    public func enviar(_ e: Evento) {
        candado.lock(); defer { candado.unlock() }
        switch e {
        case .baja(let x, let y): vivo.x = x; vivo.y = y; vivo.boton = true
        case .sube(let x, let y): vivo.x = x; vivo.y = y; vivo.boton = false
        case .tecla: break
        }
        cola.append(e)
    }
    public var nombrePelicula: String { escena?.nombre ?? "" }
    public var cuadroActual: Int { escena?.actual ?? 0 }
    public var etiquetas: [(cuadro: Int, nombre: String)] { escena?.etiquetas ?? [] }
    public func irA(_ etiqueta: String) { if let c = escena.cuadro(.texto(etiqueta)) { escena.salto = c } }
    public func irA(pelicula: String) { cambioPendiente = (.int(1), pelicula) }
    public var peliculas: [String] { ficheros.values.flatMap { $0 }.map { $0.lastPathComponent.uppercased() }.sorted() }
    public func global(_ n: String) -> String { lingo.globales[n.lowercased()]?.cadena ?? "" }
    public var volcado: String {
        ([escena] + ventanas.compactMap { $0.abierta ? $0.pelicula : nil }).compactMap { $0 }.map { p in
            "\(p.nombre) c\(p.actual) " + p.canales.enumerated().filter { $0.1.d.miembro != 0 }.map { i, c in
                let r = p.rectDe(c.d) ?? Rect()
                let a = c.d.guion != 0 || p.guion(c.d.miembro) != nil
                return "\n  \(i + 1)\(c.marioneta ? "P" : "")\(c.visible ? "" : " oculto")\(a ? " *" : "") m\(c.d.miembro) \(p.reparto[c.d.miembro].map { "\($0.tipo) '\($0.nombre)'" } ?? "¿?") tinta\(c.d.tinta) [\(r.l),\(r.t),\(r.r),\(r.b)] fg\(c.d.fg) bg\(c.d.bg) g\(c.d.guion)"
            }.joined()
        }.joined(separator: "\n")
    }

    // Ayudas para las pruebas automáticas.
    public func sprite(_ n: Int) -> (miembro: Int, visible: Bool, x0: Int, y0: Int, x1: Int, y1: Int)? {
        guard let c = escena.canal(n), let r = escena.rectDe(c.d) else { return nil }
        return (c.d.miembro, c.visible, r.l, r.t, r.r, r.b)
    }
    /// Un punto de la pantalla en el que un clic llega al sprite `n`.
    public func puntoPulsable(_ n: Int) -> (Int, Int)? {
        guard let s = sprite(n) else { return nil }
        var mejor: (Int, (Int, Int))?
        for y in stride(from: max(0, s.y0), to: min(s.y1, escena.h), by: 3) { for x in stride(from: max(0, s.x0), to: min(s.x1, escena.w), by: 3) where escena.activoEn(x, y) == n {
            let d = abs(x - (s.x0 + s.x1) / 2) + abs(y - (s.y0 + s.y1) / 2)
            if d < mejor?.0 ?? .max { mejor = (d, (x, y)) }
        } }
        return mejor?.1
    }

    func aviso(_ s: String) {
        avisos[s, default: 0] += 1
        if avisos[s] == 1 { alAvisar?("[\(contexto?.nombre ?? "") c\(contexto?.actual ?? 0)] \(s)") }
    }

    // MARK: Bucle principal

    @discardableResult
    public func cargar(_ nombre: String, en cuadro: String = "1") -> Bool { abrirEnEscena(.texto(cuadro), nombre) }

    private func leer(_ nombre: String) -> Pelicula? {
        if let g = juego, nombre == g.nombre, let p = Pelicula(nombre: g.nombre, datos: g.datos, base: g.base, j: self) { return p }
        // Las rutas pueden venir al estilo de Windows o de Mac; la extensión es opcional.
        let ruta = nombre.uppercased().split(whereSeparator: { "\\:/".contains($0) }).map(String.init)
        var n = ruta.last ?? ""
        for x in [".DXR", ".DIR"] where n.hasSuffix(x) { n = String(n.dropLast(4)) }
        // Si el nombre se repite, gana el que comparte más carpetas con la ruta pedida.
        func comun(_ u: URL) -> Int { zip(u.deletingLastPathComponent().pathComponents.reversed(), ruta.dropLast().reversed()).prefix { $0.uppercased() == $1 }.count }
        guard let u = ficheros[n]?.max(by: { comun($0) < comun($1) }), let d = try? Data(contentsOf: u),
              let p = Pelicula(nombre: u.lastPathComponent.uppercased(), datos: [UInt8](d), j: self) else {
            aviso("no puedo abrir la película «\(nombre)»"); return nil
        }
        return p
    }
    private func abrirEnEscena(_ donde: Valor, _ nombre: String) -> Bool {
        if let e = escena { contexto = e; e.mensaje("stopmovie") }
        cambioPendiente = nil
        guard let p = leer(nombre) else { return false }
        for v in ventanas { v.abierta = false; v.pelicula = nil }
        for c in 1...2 { sonidos[c].marioneta = false; sonidos[c].ultimo = 0; if sonidos[c].fin == .infinity { silenciar(c) } }
        cacheTexto.removeAll()
        // Se conserva la imagen anterior por si el primer fotograma lleva transición.
        if let e = escena, e.w == p.w, e.h == p.h { p.bufer = e.bufer }
        escena = p; contexto = p; origenPulsado = nil
        p.iniciar(en: p.cuadro(donde) ?? 1)
        return true
    }

    /// Ejecuta un paso del bucle. El hilo del motor la llama continuamente.
    public func paso() {
        guard escena != nil else { return }
        while let e = siguiente() { tratar(e); if cambioPendiente != nil { break } }
        if let (d, n) = cambioPendiente { if !abrirEnEscena(d, n) { cambioPendiente = nil } ; return }
        fundidos()
        var hecho = escena.avanzar()
        for v in ventanas where v.abierta && cambioPendiente == nil { if v.pelicula?.avanzar() == true { hecho = true } }
        if !hecho {
            let t = ([escena] + ventanas.map { $0.abierta ? $0.pelicula : nil }).compactMap { $0?.proximo }.min()! - reloj.ahora
            if escena.arrastre != nil { actualizarEscena() }
            reloj.dormir(max(0.001, min(t, 0.004)))
        }
    }
    public func correr() { while !parar { conPiscina { paso() } } }

    private func siguiente() -> Evento? { candado.lock(); defer { candado.unlock() }; return cola.isEmpty ? nil : cola.removeFirst() }

    private func peliculaEn(_ x: Int, _ y: Int) -> (Pelicula, Int, Int) {
        for v in ventanas.reversed() where v.abierta {
            if let p = v.pelicula, v.rect.contiene(x, y) { return (p, x - v.rect.l, y - v.rect.t) }
        }
        return (escena, x, y)
    }
    private func tratar(_ e: Evento) {
        switch e {
        case .baja(let x, let y):
            ratonAbajo = true
            let (p, a, b) = peliculaEn(x, y)
            origenPulsado = p
            if p.esperaClic { p.esperaClic = false; p.proximo = 0 }
            let s = p.activoEn(a, b)
            p.clickOn = s
            p.mensaje("mousedown", sprite: s)
            if let c = p.canal(s), c.d.movible { p.arrastre = (s, a - c.d.x, b - c.d.y) }
        case .sube(let x, let y):
            ratonAbajo = false
            let (p, a, b) = peliculaEn(x, y)
            if origenPulsado?.arrastre != nil { origenPulsado?.moverArrastrado(); origenPulsado?.arrastre = nil }
            p.mensaje("mouseup", sprite: p.activoEn(a, b))
        case .tecla(let t):
            tecla = t; escena.mensaje("keydown")
        }
    }

    // MARK: Pantalla

    func presentar() {
        guard let f = alPresentar else { return }
        var b = escena.bufer
        for v in ventanas where v.abierta {
            guard let p = v.pelicula, let z = v.rect.corta(Rect(l: 0, t: 0, r: escena.w, b: escena.h)) else { continue }
            for y in z.t..<z.b where y - v.rect.t < p.h {
                for x in z.l..<z.r where x - v.rect.l < p.w { b[y * escena.w + x] = p.bufer[(y - v.rect.t) * p.w + x - v.rect.l] }
            }
        }
        f(b, escena.w, escena.h)
    }
    func actualizarEscena() { contexto.dibujar(); if contexto !== escena { escena.dibujar() }; presentar() }

    func transicion(de viejo: [UInt8], en p: Pelicula, ms: Int, bloque: Int) {
        let dur = ms == 0 ? 0.25 : Double(ms) / 1000, nuevo = p.bufer, t = max(bloque, 1)
        let cols = (p.w + t - 1) / t, filas = (p.h + t - 1) / t
        let orden = Array(0..<cols * filas).shuffled(), ini = reloj.ahora
        var hechos = 0
        p.bufer = viejo
        while hechos < orden.count && !parar {
            let meta = min(orden.count, Int(Double(orden.count) * (reloj.ahora - ini + 0.03) / dur))
            while hechos < meta {
                let q = orden[hechos], x0 = q % cols * t, y0 = q / cols * t
                for y in y0..<min(y0 + t, p.h) { for x in x0..<min(x0 + t, p.w) { p.bufer[y * p.w + x] = nuevo[y * p.w + x] } }
                hechos += 1
            }
            presentar(); reloj.dormir(0.025)
        }
        p.bufer = nuevo
    }

    // MARK: Sonido

    func ocupado(_ c: Int) -> Bool { sonidos.indices.contains(c) && sonidos[c].fin > reloj.ahora }
    private func silenciar(_ c: Int) {
        guard sonidos.indices.contains(c) else { return }
        sonidos[c].fin = -1; sonidos[c].fundido = nil; audio?.parar(c)
    }
    private func tocar(_ c: Int, _ m: Miembro) {
        guard let s = m.sonido else { aviso("sonido \(m.num) ilegible"); return }
        sonidos[c].fin = s.bucle ? .infinity : reloj.ahora + s.duracion
        sonidos[c].fundido = nil
        audio?.volumen(c, 1); audio?.tocar(c, s)
    }
    func sonidoPartitura(_ c: Int, _ n: Int, _ p: Pelicula) {
        let cambia = sonidos[c].ultimo != n
        sonidos[c].ultimo = n
        guard cambia, !sonidos[c].marioneta else { return }
        if n == 0 { silenciar(c) } else if let m = p.sonido(.int(n)) { tocar(c, m) }
    }
    private func fundidos() {
        for c in 1..<sonidos.count {
            guard let (a, b) = sonidos[c].fundido else { continue }
            let q = (reloj.ahora - a) / max(b - a, 0.001)
            if q >= 1 { silenciar(c) } else { audio?.volumen(c, Float(1 - q)) }
        }
    }

    // MARK: Servicios para Lingo

    var ticks: Int { Int(reloj.ahora * 60) }
    private var instantanea: (x: Int, y: Int, boton: Bool, mayus: Bool, opcion: Bool) { candado.lock(); defer { candado.unlock() }; return vivo }
    func raton(en p: Pelicula) -> (Int, Int) {
        let v = instantanea
        if let q = p.ventana { return (v.x - q.rect.l, v.y - q.rect.t) }
        return (v.x, v.y)
    }
    private var vueltas = 0
    func latido() { vueltas += 1; if vueltas & 63 == 0 { reloj.dormir(0.0005) } }

    func propGlobal(_ n: String, _ a: [Valor]) -> Valor {
        switch n {
        case "clickon": return .int(contexto.clickOn)
        case "frame": return .int(contexto.actual)
        case "ticks": return .int(ticks)
        case "timer": return .int(ticks - inicioTimer)
        case "shiftdown": return .bool(instantanea.mayus)
        case "optiondown": return .bool(instantanea.opcion)
        case "mousev": return .int(raton(en: contexto).1)
        case "mouseh": return .int(raton(en: contexto).0)
        case "mousedown": return .bool(ratonAbajo && instantanea.boton)
        case "mouseup": return .bool(!(ratonAbajo && instantanea.boton))
        case "machinetype": return .int(256)
        case "pathname": return .texto("")
        case "stageleft", "stagetop": return .int(0)
        case "stageright": return .int(escena.w)
        case "stagebottom": return .int(escena.h)
        case "key": return .texto(tecla)
        default: aviso("the \(n) sin implementar"); return .int(0)
        }
    }
    func leerProp(_ o: Valor, _ n: String) -> Valor {
        switch o {
        case .miembro(let i, let p):
            guard let m = p.reparto[i] else { return .vacio }
            switch n { case "text": return .texto(m.texto); case "name": return .texto(m.nombre); case "number": return .int(i); default: break }
        case .objeto(let x): return x.props[n] ?? .vacio
        default: break
        }
        aviso("leer .\(n) sin implementar"); return .vacio
    }
    func ponerProp(_ o: Valor, _ n: String, _ v: Valor) {
        switch (o, n) {
        case (.miembro(let i, let p), "text"): p.reparto[i]?.texto = v.cadena
        case (.miembro(let i, let p), "scripttext"): p.reparto[i]?.guionAnulado = true
        case (.ventana(let w), "rect"): if case .lista(let l) = v, l.v.count == 4 { w.rect = Rect(l: l.v[0].entero, t: l.v[1].entero, r: l.v[2].entero, b: l.v[3].entero) }
        case (.ventana(let w), "filename"):
            w.fichero = v.cadena
            // Al libro de la playa le falta la lámina 9: en ese caso se usa la 0.
            if let p = leer(v.cadena) ?? leer(String(v.cadena.dropLast()) + "0") { p.ventana = w; w.pelicula = p }
        case (.ventana, "windowtype"), (.ventana, "modal"), (.escenario, "modal"): break
        case (.objeto(let x), _): x.props[n] = v
        default: aviso("poner .\(n) sin implementar")
        }
    }

    private func clave(_ p: ListaProp, _ k: Valor) -> Int? { p.k.firstIndex { $0.igual(k) } }

    func funcion(_ n: String, _ a: [Valor]) -> Valor {
        let uno = a.first ?? .vacio, dos = a.count > 1 ? a[1] : .vacio
        switch n {
        case "go":
            if a.count > 1 {
                if let v = contexto.ventana { if let p = leer(dos.cadena) { p.ventana = v; v.pelicula = p; p.iniciar(en: p.cuadro(uno) ?? 1) } }
                else { cambioPendiente = (uno, dos.cadena) }
            } else if let c = contexto.cuadro(uno) { contexto.salto = c } else { aviso("etiqueta «\(uno.cadena)» inexistente") }
        case "puppetsound":
            let arg = a.count > 1 ? dos : uno, c = a.count > 1 ? uno.entero : 1
            guard sonidos.indices.contains(c), c > 0 else { break }
            if case .int(0) = arg { silenciar(c); sonidos[c].marioneta = false; break }
            if let m = contexto.sonido(arg) ?? escena.sonido(arg) { sonidos[c].marioneta = true; tocar(c, m) }
            else { aviso("sonido «\(arg.cadena)» inexistente") }
        case "sound":
            guard case .simbolo(let q) = uno, sonidos.indices.contains(dos.entero), dos.entero > 0 else { break }
            let c = dos.entero
            if q == "stop" { silenciar(c) }
            else if q == "fadeout", ocupado(c) { sonidos[c].fundido = (reloj.ahora, reloj.ahora + Double(a.count > 2 ? a[2].entero : 15) / 60) }
        case "soundbusy": return .bool(ocupado(uno.entero))
        case "updatestage": fundidos(); actualizarEscena()
        case "puppettempo": tempoMarioneta = uno.entero > 0 ? Double(uno.entero) : nil
        case "puppetsprite": contexto.canal(uno.entero)?.marioneta = dos.cierto
        case "cast", "member": if let m = contexto.miembro(uno) { return .miembro(m.num, contexto) }; aviso("cast \(uno.cadena) inexistente")
        case "random": return .int(Int.random(in: 1...max(1, uno.entero)))
        case "cursor":
            switch uno.entero { case 200: alCursor?(.oculto); case 4: alCursor?(.espera); default: alCursor?(.flecha) }
        case "starttimer": inicioTimer = ticks
        case "rollover": let (x, y) = raton(en: contexto); return .bool(contexto.encima(uno.entero, x, y))
        case "nothing": reloj.dormir(0.001)
        case "label": return .int(contexto.cuadro(uno) ?? 0)
        case "marker": return .int(contexto.marcador(uno.entero))
        case "preload", "ramneeded", "put": break
        case "beep": alPitar?()
        case "halt", "quit": detener()
        case "abs": return uno.esReal ? .real(abs(uno.numero)) : .int(abs(uno.entero))
        case "integer": return .int(Int(uno.numero.rounded()))
        case "rect": return .lista(Lista(a))
        case "script": if let g = contexto.guion(uno) { return .guion(g) }; aviso("script «\(uno.cadena)» inexistente")
        case "clearglobals": lingo.globales.removeAll()
        case "window":
            let k = uno.cadena.lowercased()
            if let v = ventanas.first(where: { $0.nombre == k }) { return .ventana(v) }
            let v = Ventana(k); ventanas.append(v); return .ventana(v)
        case "open":
            if case .ventana(let v) = uno, let p = v.pelicula, !v.abierta {
                v.abierta = true
                let antes = contexto; contexto = p; p.iniciar(en: 1); contexto = antes
            }
        case "close", "forget": if case .ventana(let v) = uno { v.abierta = false; presentar() }
        case "printfrom":
            contexto.dibujar()
            let p = contexto!, an = min(p.w, p.ventana?.rect.w ?? p.w), al = min(p.h, p.ventana?.rect.h ?? p.h)
            alImprimir?((0..<al).flatMap { p.bufer[($0 * p.w)..<($0 * p.w + an)] }, an, al)
        case "count":
            if case .lista(let l) = uno { return .int(l.v.count) }; if case .prop(let p) = uno { return .int(p.v.count) }; return .int(0)
        case "getat", "getprop", "getaprop":
            if case .lista(let l) = uno { let i = dos.entero - 1; return l.v.indices.contains(i) ? l.v[i] : .vacio }
            if case .prop(let p) = uno {
                if n == "getat" { let i = dos.entero - 1; return p.v.indices.contains(i) ? p.v[i] : .vacio }
                if let i = clave(p, dos) { return p.v[i] }
            }
        case "setat":
            guard a.count > 2 else { break }
            let i = dos.entero - 1
            if case .lista(let l) = uno, i >= 0, i < 100_000 { while l.v.count <= i { l.v.append(.int(0)) }; l.v[i] = a[2] }
            if case .prop(let p) = uno, p.v.indices.contains(i) { p.v[i] = a[2] }
        case "add", "append": if case .lista(let l) = uno { l.v.append(dos) }
        case "addprop": if a.count > 2, case .prop(let p) = uno { p.k.append(dos); p.v.append(a[2]) }
        case "setprop", "setaprop":
            if a.count > 2, case .prop(let p) = uno { if let i = clave(p, dos) { p.v[i] = a[2] } else if n == "setaprop" { p.k.append(dos); p.v.append(a[2]) } }
        default: aviso("función «\(n)» sin implementar")
        }
        return .vacio
    }
}
