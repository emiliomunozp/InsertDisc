// The only parts of the core that depend on the operating system: drawing text and freeing memory.
import Foundation
#if canImport(CoreText)
import CoreText
import CoreGraphics

/// w×h mask of the text (255 = ink). alignment: 0 left, 1 center, -1 right.
func rasterizeText(_ t: String, _ w: Int, _ h: Int, size: Int, bold: Bool, italic: Bool, alignment: Int) -> [UInt8]? {
    var f = CTFontCreateWithName("Helvetica" as CFString, CGFloat(size), nil)
    var traits: CTFontSymbolicTraits = []
    if bold { traits.insert(.traitBold) }
    if italic { traits.insert(.traitItalic) }
    if let g = CTFontCreateCopyWithSymbolicTraits(f, CGFloat(size), nil, traits, traits) { f = g }
    var al: CTTextAlignment = alignment == 1 ? .center : alignment == -1 ? .right : .left
    let ps = withUnsafeBytes(of: &al) { p -> CTParagraphStyle in
        var s = CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: p.baseAddress!)
        return CTParagraphStyleCreate(&s, 1)
    }
    let at = NSAttributedString(string: t, attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): f,
        NSAttributedString.Key(kCTParagraphStyleAttributeName as String): ps,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)])
    var gray = [UInt8](repeating: 0, count: w * h)
    gray.withUnsafeMutableBytes { p in
        guard let ctx = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return }
        ctx.setShouldAntialias(false); ctx.setAllowsAntialiasing(false)
        let height = h + size * 2
        let frame = CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(at), CFRange(), CGPath(rect: CGRect(x: 0, y: h - height, width: w, height: height), transform: nil), nil)
        CTFrameDraw(frame, ctx)
    }
    return gray
}
public func withPool(_ f: () -> Void) { autoreleasepool(invoking: f) }
#elseif os(Windows)
import CWin32

func rasterizeText(_ t: String, _ w: Int, _ h: Int, size: Int, bold: Bool, italic: Bool, alignment: Int) -> [UInt8]? {
    var gray = [UInt8](repeating: 0, count: w * h)
    let ok = gray.withUnsafeMutableBufferPointer { rp_text(t, Int32(w), Int32(h), Int32(size), bold ? 1 : 0, italic ? 1 : 0, Int32(alignment), $0.baseAddress) }
    return ok != 0 ? gray : nil
}
public func withPool(_ f: () -> Void) { f() }
#else
func rasterizeText(_ t: String, _ w: Int, _ h: Int, size: Int, bold: Bool, italic: Bool, alignment: Int) -> [UInt8]? { nil }
public func withPool(_ f: () -> Void) { f() }
#endif
