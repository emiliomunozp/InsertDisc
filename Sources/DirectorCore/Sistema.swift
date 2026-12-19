// Lo único del núcleo que depende del sistema operativo: dibujar letras y liberar memoria.
import Foundation
#if canImport(CoreText)
import CoreText
import CoreGraphics

/// Máscara w×h del texto (255 = tinta). alineacion: 0 izquierda, 1 centro, -1 derecha.
func rasterizarTexto(_ t: String, _ w: Int, _ h: Int, tam: Int, negrita: Bool, cursiva: Bool, alineacion: Int) -> [UInt8]? {
    var f = CTFontCreateWithName("Helvetica" as CFString, CGFloat(tam), nil)
    var rasgos: CTFontSymbolicTraits = []
    if negrita { rasgos.insert(.traitBold) }
    if cursiva { rasgos.insert(.traitItalic) }
    if let g = CTFontCreateCopyWithSymbolicTraits(f, CGFloat(tam), nil, rasgos, rasgos) { f = g }
    var al: CTTextAlignment = alineacion == 1 ? .center : alineacion == -1 ? .right : .left
    let ps = withUnsafeBytes(of: &al) { p -> CTParagraphStyle in
        var s = CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: p.baseAddress!)
        return CTParagraphStyleCreate(&s, 1)
    }
    let at = NSAttributedString(string: t, attributes: [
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
    return gris
}
public func conPiscina(_ f: () -> Void) { autoreleasepool(invoking: f) }
#elseif os(Windows)
import CWin32

func rasterizarTexto(_ t: String, _ w: Int, _ h: Int, tam: Int, negrita: Bool, cursiva: Bool, alineacion: Int) -> [UInt8]? {
    var gris = [UInt8](repeating: 0, count: w * h)
    let ok = gris.withUnsafeMutableBufferPointer { rp_text(t, Int32(w), Int32(h), Int32(tam), negrita ? 1 : 0, cursiva ? 1 : 0, Int32(alineacion), $0.baseAddress) }
    return ok != 0 ? gris : nil
}
public func conPiscina(_ f: () -> Void) { f() }
#else
func rasterizarTexto(_ t: String, _ w: Int, _ h: Int, tam: Int, negrita: Bool, cursiva: Bool, alineacion: Int) -> [UInt8]? { nil }
public func conPiscina(_ f: () -> Void) { f() }
#endif
