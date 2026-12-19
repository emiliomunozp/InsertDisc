public enum Paleta {
    /// Paleta de sistema de Macintosh (256 colores), la que usa Director con clut -1.
    public static let mac: [(UInt8, UInt8, UInt8)] = {
        var p: [(UInt8, UInt8, UInt8)] = []
        for r in 0..<6 { for g in 0..<6 { for b in 0..<6 where !(r == 5 && g == 5 && b == 5) {
            p.append((UInt8(255 - 51 * r), UInt8(255 - 51 * g), UInt8(255 - 51 * b)))
        } } }
        let rampa: [UInt8] = [0xee, 0xdd, 0xbb, 0xaa, 0x88, 0x77, 0x55, 0x44, 0x22, 0x11]
        for v in rampa { p.append((v, 0, 0)) }
        for v in rampa { p.append((0, v, 0)) }
        for v in rampa { p.append((0, 0, v)) }
        for v in rampa { p.append((v, v, v)) }
        p.append((0, 0, 0))
        return p
    }()
    static func cercano(_ r: Int, _ g: Int, _ b: Int) -> Int {
        var mejor = 0, dist = Int.max
        for (i, c) in mac.enumerated() {
            let a = Int(c.0) - r, e = Int(c.1) - g, f = Int(c.2) - b, d = a * a + e * e + f * f
            if d < dist { dist = d; mejor = i }
        }
        return mejor
    }
}
