public enum Palette {
    /// Macintosh system palette (256 colors), used by Director for clut -1.
    public static let mac: [(UInt8, UInt8, UInt8)] = {
        var p: [(UInt8, UInt8, UInt8)] = []
        for r in 0..<6 { for g in 0..<6 { for b in 0..<6 where !(r == 5 && g == 5 && b == 5) {
            p.append((UInt8(255 - 51 * r), UInt8(255 - 51 * g), UInt8(255 - 51 * b)))
        } } }
        let ramp: [UInt8] = [0xee, 0xdd, 0xbb, 0xaa, 0x88, 0x77, 0x55, 0x44, 0x22, 0x11]
        for v in ramp { p.append((v, 0, 0)) }
        for v in ramp { p.append((0, v, 0)) }
        for v in ramp { p.append((0, 0, v)) }
        for v in ramp { p.append((v, v, v)) }
        p.append((0, 0, 0))
        return p
    }()
}

/// The 256 colors in use. Index 0 is white and 255 black, as in the files.
public final class Colors {
    public typealias RGB = (UInt8, UInt8, UInt8)
    public static let mac = Colors(Palette.mac)
    public let rgb: [RGB]
    init(_ c: [RGB]) { rgb = c }
    /// "CLUT" resource: 16-bit components.
    convenience init?(clut c: Bytes) {
        guard c.count >= 6 else { return nil }
        self.init((0..<256).map { (UInt8(c.u8(6 * $0)), UInt8(c.u8(6 * $0 + 2)), UInt8(c.u8(6 * $0 + 4))) })
    }
    private var cache: [Int: UInt8] = [:]
    func nearest(_ r: Int, _ g: Int, _ b: Int) -> UInt8 {
        let k = r << 16 | g << 8 | b
        if let x = cache[k] { return x }
        var best = 0, dist = Int.max
        for (i, c) in rgb.enumerated() {
            let a = Int(c.0) - r, e = Int(c.1) - g, f = Int(c.2) - b, d = a * a + e * e + f * f
            if d < dist { dist = d; best = i }
        }
        cache[k] = UInt8(best)
        return UInt8(best)
    }
    /// For each color of another palette, the closest one here.
    func translation(from o: Colors) -> [UInt8] { o.rgb.map { nearest(Int($0.0), Int($0.1), Int($0.2)) } }
}
