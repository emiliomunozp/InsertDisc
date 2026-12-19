import Foundation

final class Mapa8 {
    let w: Int, h: Int
    var px: [UInt8]
    let unBit: Bool
    init(w: Int, h: Int, px: [UInt8], unBit: Bool) { self.w = w; self.h = h; self.px = px; self.unBit = unBit }
    /// 1 = opaco; el blanco conectado con el borde es transparente (tinta Matte).
    lazy var matte: [UInt8] = {
        var m = [UInt8](repeating: 1, count: w * h)
        var pila: [Int] = []
        func ver(_ i: Int) { if m[i] == 1 && px[i] == 0 { m[i] = 0; pila.append(i) } }
        guard w > 0, h > 0 else { return m }
        for x in 0..<w { ver(x); ver((h - 1) * w + x) }
        for y in 0..<h { ver(y * w); ver(y * w + w - 1) }
        while let i = pila.popLast() {
            let x = i % w
            if x > 0 { ver(i - 1) }
            if x < w - 1 { ver(i + 1) }
            if i >= w { ver(i - w) }
            if i < w * (h - 1) { ver(i + w) }
        }
        return m
    }()
}

public final class Sonido {
    public let nombre: String
    public let muestras: [Float]
    public let hz: Double
    public let bucle: Bool
    public var duracion: Double { Double(muestras.count) / hz }
    init(nombre: String, muestras: [Float], hz: Double, bucle: Bool) {
        self.nombre = nombre; self.muestras = muestras; self.hz = hz; self.bucle = bucle
    }
}

struct Rect: Equatable {
    var l = 0, t = 0, r = 0, b = 0
    var w: Int { r - l }
    var h: Int { b - t }
    func contiene(_ x: Int, _ y: Int) -> Bool { x >= l && x < r && y >= t && y < b }
    func corta(_ o: Rect) -> Rect? {
        let q = Rect(l: max(l, o.l), t: max(t, o.t), r: min(r, o.r), b: min(b, o.b))
        return q.w > 0 && q.h > 0 ? q : nil
    }
    func dentro(_ o: Rect) -> Bool { l >= o.l && t >= o.t && r <= o.r && b <= o.b }
    func movido(_ x: Int, _ y: Int) -> Rect { Rect(l: l + x, t: t + y, r: r + x, b: b + y) }
}

/// Un miembro del reparto («cast member»).
final class Miembro {
    enum Tipo: Int { case nada = 0, bitmap, filmLoop, texto, paleta, picture, sonido, boton, forma, pelicula, video, guion, rtf, ole, transicion }
    let num: Int
    let tipo: Tipo
    let nombre: String
    let banderas: Int
    let esp: Bytes
    let resID: Int
    unowned let archivo: ArchivoRIFX
    var rect = Rect()
    var regX = 0, regY = 0
    var texto = "" { didSet { if texto != oldValue { version += 1 } } }
    var colorTexto: Int? { didSet { version += 1 } }
    var version = 0
    var guionAnulado = false

    init(num: Int, resID: Int, archivo: ArchivoRIFX) {
        self.num = num; self.resID = resID; self.archivo = archivo
        let c = archivo.chunk(resID)
        tipo = Tipo(rawValue: c.u32(0)) ?? .nada
        let il = c.u32(4), info = c.sub(12, il)
        esp = c.sub(12 + il, c.u32(8))
        banderas = il > 16 ? info.u32(12) : 0
        var n = ""
        if il > 20 {
            let o = info.u32(0), cuenta = info.u16(o), base = o + 2 + 4 * cuenta + 4
            if cuenta > 1 {
                let a = info.u32(o + 2 + 4), p = base + a
                let fin = cuenta > 2 ? info.u32(o + 2 + 8) : info.u32(o + 2 + 4 * cuenta)
                if fin > a { n = info.text(p + 1, info.u8(p)) }
            }
        }
        nombre = n
        switch tipo {
        case .bitmap:
            rect = leerRect(2); regY = esp.i16(18) - rect.t; regX = esp.i16(20) - rect.l
        case .filmLoop:
            rect = leerRect(0); regX = rect.w / 2; regY = rect.h / 2
        case .forma: rect = leerRect(2)
        case .texto, .boton:
            rect = leerRect(14)
            if let s = archivo.hijo(resID, "STXT") { texto = s.text(s.u32(0), s.u32(4)).replacingOccurrences(of: "\r", with: "\n") }
        default: break
        }
    }
    private func leerRect(_ o: Int) -> Rect { Rect(l: esp.i16(o + 2), t: esp.i16(o), r: esp.i16(o + 6), b: esp.i16(o + 4)) }

    lazy var mapa: Mapa8? = {
        guard tipo == .bitmap, rect.w > 0, rect.h > 0, let d = archivo.hijo(resID, "BITD") else { return nil }
        let paso = esp.u16(0) & 0x3fff, w = rect.w, h = rect.h
        let bits = esp.u16(0) & 0x8000 != 0 ? esp.u8(23) : 1
        let total = paso * h
        var crudo = [UInt8](); crudo.reserveCapacity(total)
        if d.count >= total { crudo = Array(d.d[0..<total]) } else {
            var i = 0
            while i < d.count && crudo.count < total {
                let n = Int(d.d[i]); i += 1
                if n < 128 { let f = min(i + n + 1, d.count); crudo.append(contentsOf: d.d[i..<f]); i = f }
                else if i < d.count { crudo.append(contentsOf: repeatElement(d.d[i], count: 257 - n)); i += 1 }
            }
            while crudo.count < total { crudo.append(0) }
        }
        var px = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                if bits == 1 { if crudo[y * paso + (x >> 3)] & (0x80 >> UInt8(x & 7)) != 0 { px[y * w + x] = 255 } }
                else if x < paso { px[y * w + x] = crudo[y * paso + x] }
            }
        }
        return Mapa8(w: w, h: h, px: px, unBit: bits == 1)
    }()

    lazy var sonido: Sonido? = {
        guard tipo == .sonido, let s = archivo.hijo(resID, "snd ") else { return nil }
        var p: Int
        if s.u16(0) == 1 { p = 4 + 6 * s.u16(2) } else { p = 4 }
        let nCmd = s.u16(p); p += 2
        var cab = -1
        for i in 0..<nCmd where s.u16(p + 8 * i) & 0x7fff == 0x51 { cab = s.u32(p + 8 * i + 4) }
        guard cab >= 0 else { return nil }
        let hz = Double(s.u32(cab + 8)) / 65536, cod = s.u8(cab + 20)
        var n = s.u32(cab + 4), canales = 1, bits = 8, datos = cab + 22
        if cod == 0xff { canales = max(1, n); n = s.u32(cab + 22); bits = s.u16(cab + 48); datos = cab + 64 }
        else if cod != 0 { return nil }
        var m = [Float](); m.reserveCapacity(n)
        for i in 0..<n {
            if bits == 16 {
                let o = datos + i * canales * 2; if o + 1 >= s.count { break }
                m.append(Float(s.i16(o)) / 32768)
            } else {
                let o = datos + i * canales; if o >= s.count { break }
                m.append((Float(s.d[o]) - 128) / 128)
            }
        }
        return m.isEmpty || hz < 1000 ? nil : Sonido(nombre: nombre, muestras: m, hz: hz, bucle: banderas & 16 == 0)
    }()

    lazy var bucle: Partitura? = archivo.hijo(resID, "SCVW").map { Partitura($0) }
    lazy var estilo: Bytes? = archivo.hijo(resID, "STXT")
}

/// Datos de un sprite en un fotograma.
struct DatosSprite: Equatable {
    var tipo = 0, tinta = 0, estirado = false
    var miembro = 0, guion = 0
    var fg = 255, bg = 0
    var x = 0, y = 0, w = 0, h = 0
    var movible = false
    var grosor = 0
}

struct Cuadro {
    var guion = 0, son1 = 0, son2 = 0, transicion = 0, tempo = 0
    var sprites: [DatosSprite] = []
}

/// Partitura («score»): fotogramas comprimidos por diferencias.
final class Partitura {
    private(set) var cuadros: [Cuadro] = []
    init(_ c: Bytes) {
        // Algunas películas declaran 0 fotogramas: entonces manda la longitud de los datos.
        let tam = c.u16(14), canales = c.u16(16), total = c.u32(8) > 0 ? c.u32(8) : 100_000
        guard tam == 24 else { return }
        var buf = [UInt8](repeating: 0, count: tam * max(canales, 2))
        var p = max(c.u32(4), 18)
        while p + 2 <= c.count && cuadros.count < total {
            let n = c.u16(p), fin = min(p + n, c.count)
            if n < 2 { break }
            p += 2
            while p + 4 <= fin {
                let l = c.u16(p), o = c.u16(p + 2); p += 4
                for i in 0..<l where o + i < buf.count { buf[o + i] = UInt8(c.u8(p + i)) }
                p += l
            }
            p = fin
            let b = Bytes(buf)
            var f = Cuadro(guion: b.u16(2), son1: b.u16(6), son2: b.u16(10), transicion: b.u16(14), tempo: b.u8(21))
            for s in 0..<max(0, canales - 2) {
                let o = 48 + 24 * s
                var d = DatosSprite()
                d.tipo = b.u8(o); d.tinta = b.u8(o + 1) & 63; d.estirado = b.u8(o + 1) & 0x80 != 0
                d.miembro = b.u16(o + 4); d.guion = b.u16(o + 8)
                d.fg = b.u8(o + 10); d.bg = b.u8(o + 11)
                d.y = b.i16(o + 12); d.x = b.i16(o + 14); d.h = b.i16(o + 16); d.w = b.i16(o + 18)
                d.movible = b.u8(o + 20) & 0x80 != 0; d.grosor = b.u8(o + 22) & 3
                if d.tipo == 0 { d.miembro = 0 }
                f.sprites.append(d)
            }
            cuadros.append(f)
        }
    }
}
