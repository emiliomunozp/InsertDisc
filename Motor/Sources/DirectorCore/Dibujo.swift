import Foundation
import CoreText
import CoreGraphics

extension Pelicula {
    func dibujar() {
        moverArrastrado()
        let todo = Rect(l: 0, t: 0, r: w, b: h), an = w
        bufer.withUnsafeMutableBufferPointer { b in
            b.update(repeating: fondo)
            for c in canales where c.visible && c.d.miembro != 0 { pintar(c.d, c.pasoBucle, b, an, todo, 0, 0, 0) }
        }
    }

    private func pintar(_ d: DatosSprite, _ paso: Int, _ b: UnsafeMutableBufferPointer<UInt8>, _ an: Int, _ clip: Rect, _ ox: Int, _ oy: Int, _ nivel: Int) {
        guard nivel < 4, let m = miembro(.int(d.miembro)), let r0 = rectDe(d) else { return }
        let r = r0.movido(ox, oy)
        guard let z = r.corta(clip) else { return }
        switch m.tipo {
        case .bitmap:
            if let p = m.mapa { copiar(p, r, z, d.tinta, UInt8(d.fg), UInt8(d.bg), b, an) }
        case .forma: forma(m, d, r, z, b, an)
        case .texto, .boton:
            if let p = textoRasterizado(m, r.w, r.h, d) { copiar(p, r, z, d.tinta == 0 ? 0 : 36, 255, UInt8(d.bg), b, an) }
        case .filmLoop:
            guard let l = m.bucle, !l.cuadros.isEmpty else { return }
            let bucle = m.esp.u32(8) & 32 == 0
            let n = bucle ? paso % l.cuadros.count : min(paso, l.cuadros.count - 1)
            for s in l.cuadros[n].sprites where s.miembro != 0 {
                pintar(s, paso, b, an, z, r.l - m.rect.l, r.t - m.rect.t, nivel + 1)
            }
        default: break
        }
    }

    private func copiar(_ p: Mapa8, _ r: Rect, _ z: Rect, _ tinta: Int, _ fg: UInt8, _ bg: UInt8, _ b: UnsafeMutableBufferPointer<UInt8>, _ an: Int) {
        let matte = tinta == 8 || tinta == 9 ? p.matte : []
        let columnas = (z.l..<z.r).map { ($0 - r.l) * p.w / r.w }
        let color = p.unBit || fg != 255 || bg != 0
        p.px.withUnsafeBufferPointer { src in
            for y in z.t..<z.b {
                let fs = (y - r.t) * p.h / r.h * p.w, fd = y * an + z.l
                for (i, cx) in columnas.enumerated() {
                    let q = fs + cx, crudo = src[q]
                    if !matte.isEmpty && matte[q] == 0 { continue }
                    var v = crudo
                    if color { if crudo == 255 { v = fg } else if crudo == 0 { v = bg } }
                    let o = fd + i
                    switch tinta {
                    case 0, 8, 9: b[o] = v
                    case 36: if crudo != (p.unBit ? 0 : bg) { b[o] = v }
                    case 1: if crudo != 0 { b[o] = v }
                    case 2: b[o] ^= crudo
                    case 3: b[o] &= ~crudo
                    case 4: b[o] = ~v
                    case 5: if crudo != 255 { b[o] = ~v }
                    case 6: b[o] ^= ~crudo
                    case 7: b[o] &= crudo
                    default: if crudo != 0 { b[o] = v }
                    }
                }
            }
        }
    }

    private func forma(_ m: Miembro, _ d: DatosSprite, _ r: Rect, _ z: Rect, _ b: UnsafeMutableBufferPointer<UInt8>, _ an: Int) {
        let tipo = m.esp.u16(0), lleno = m.esp.u8(14) != 0, grosor = m.esp.u8(15) - 1, c = UInt8(d.fg)
        if tipo == 4 {
            guard grosor > 0 else { return }
            let n = max(r.w, r.h, 1), sube = m.esp.u8(16) == 6
            for i in 0...n {
                let x = r.l + i * max(0, r.w - 1) / n, dy = i * max(0, r.h - 1) / n, y = sube ? r.b - 1 - dy : r.t + dy
                for a in 0..<grosor { for e in 0..<grosor where z.contiene(x + a, y + e) { b[(y + e) * an + x + a] = c } }
            }
            return
        }
        guard lleno || grosor > 0, !(d.tinta == 36 && d.fg == d.bg) else { return }
        for y in z.t..<z.b { for x in z.l..<z.r {
            if tipo == 3 {
                let q = { (g: Int) -> Bool in
                    let rx = Double(r.w) / 2 - Double(g), ry = Double(r.h) / 2 - Double(g)
                    guard rx > 0, ry > 0 else { return false }
                    let u = (Double(x - r.l) + 0.5 - Double(r.w) / 2) / rx, v = (Double(y - r.t) + 0.5 - Double(r.h) / 2) / ry
                    return u * u + v * v <= 1
                }
                if q(0) && (lleno || !q(grosor)) { b[y * an + x] = c }
            } else if lleno || x < r.l + grosor || x >= r.r - grosor || y < r.t + grosor || y >= r.b - grosor { b[y * an + x] = c }
        } }
    }

    /// Texto con CoreText, sin suavizado, a índices de paleta.
    private func textoRasterizado(_ m: Miembro, _ w: Int, _ h: Int, _ d: DatosSprite) -> Mapa8? {
        let clave = "\(m.num)/\(m.version)/\(w)x\(h)"
        if let x = j.cacheTexto[clave], x.0 === m { return x.1 }
        guard w > 0, h > 0, !m.texto.isEmpty else { return nil }
        var tam = 12, negrita = false, cursiva = false, color = 255
        if let s = m.estilo {
            let o = s.u32(0) + s.u32(4)
            if s.u16(o) > 0 {
                tam = max(6, s.u16(o + 14)); negrita = s.u8(o + 12) & 1 != 0; cursiva = s.u8(o + 12) & 2 != 0
                let r = s.u8(o + 16), g = s.u8(o + 18), a = s.u8(o + 20)
                if r + g + a > 0 { color = Paleta.cercano(r, g, a) }
            }
        }
        if let c = m.colorTexto { color = c }
        var f = CTFontCreateWithName("Helvetica" as CFString, CGFloat(tam), nil)
        var rasgos: CTFontSymbolicTraits = []
        if negrita { rasgos.insert(.traitBold) }
        if cursiva { rasgos.insert(.traitItalic) }
        if let g = CTFontCreateCopyWithSymbolicTraits(f, CGFloat(tam), nil, rasgos, rasgos) { f = g }
        var al: CTTextAlignment = m.esp.i16(4) == 1 ? .center : m.esp.i16(4) == -1 ? .right : .left
        let ps = withUnsafeBytes(of: &al) { p -> CTParagraphStyle in
            var s = CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: p.baseAddress!)
            return CTParagraphStyleCreate(&s, 1)
        }
        let at = NSAttributedString(string: m.texto, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): f,
            NSAttributedString.Key(kCTParagraphStyleAttributeName as String): ps,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)])
        var gris = [UInt8](repeating: 0, count: w * h)
        gris.withUnsafeMutableBytes { p in
            guard let ctx = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return }
            ctx.setShouldAntialias(false); ctx.setAllowsAntialiasing(false)
            let alto = h + tam * 2
            let marco = CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(at), CFRange(), CGPath(rect: CGRect(x: 0, y: h - alto, width: w, height: alto), transform: nil), nil)
            CTFrameDraw(marco, ctx)
        }
        let c = UInt8(color == 0 ? 0 : color)
        let mapa = Mapa8(w: w, h: h, px: gris, unBit: true)
        for i in mapa.px.indices { mapa.px[i] = gris[i] > 127 ? 255 : 0 }
        let final = MapaTexto(mapa, c)
        if j.cacheTexto.count > 200 { j.cacheTexto.removeAll() }
        j.cacheTexto[clave] = (m, final)
        return final
    }
    /// Convierte la máscara de 1 bit en un mapa de 8 bits con el color ya aplicado.
    private func MapaTexto(_ m: Mapa8, _ c: UInt8) -> Mapa8 {
        // El blanco (0) se usa como transparente: el texto blanco pasa al gris más claro.
        Mapa8(w: m.w, h: m.h, px: m.px.map { $0 == 255 ? (c == 0 ? 245 : c) : 0 }, unBit: false)
    }
}
