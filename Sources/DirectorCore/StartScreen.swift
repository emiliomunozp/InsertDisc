/// Start screen: an old-style gray window in chunky pixels (320×240 scaled ×2).
public enum StartScreen {
    public static let w = 640, h = 480
    private static let an = 320, al = 240
    private static let button = (l: 100, t: 170, r: 220, b: 196), disc = (x: 24, y: 64)
    /// The disc and the button do the same.
    public static func inButton(_ x: Int, _ y: Int) -> Bool {
        let a = x / 2, b = y / 2
        return (a >= button.l && a < button.r && b >= button.t && b < button.b) || (a >= disc.x && a < disc.x + 80 && b >= disc.y && b < disc.y + 80)
    }

    public static func draw(pressed: Bool = false) -> [UInt8] {
        let white: UInt8 = 0, black: UInt8 = 255, gray: UInt8 = 247, shadow: UInt8 = 250
        func cube(_ r: Int, _ g: Int, _ b: Int) -> UInt8 { UInt8((5 - r) * 36 + (5 - g) * 6 + 5 - b) }
        var p = [UInt8](repeating: cube(0, 3, 3), count: an * al)
        func box(_ l: Int, _ t: Int, _ r: Int, _ b: Int, _ v: UInt8) { for y in t..<b { for x in l..<r { p[y * an + x] = v } } }
        func bevel(_ l: Int, _ t: Int, _ r: Int, _ b: Int, _ light: UInt8, _ dark: UInt8, _ g: Int) {
            for i in 0..<g {
                box(l + i, t + i, r - i, t + i + 1, light); box(l + i, t + i, l + i + 1, b - i, light)
                box(l + i, b - i - 1, r - i, b - i, dark); box(r - i - 1, t + i, r - i, b - i, dark)
            }
        }
        /// Writes inside a box; the lines are centered vertically on their real ink.
        func text(_ s: String, _ l: Int, _ t: Int, _ r: Int, _ b: Int, _ v: UInt8, bold: Bool = true, center: Bool = true) {
            let w = r - l, h = b - t
            guard let m = rasterizeText(s, w, h, size: 12, bold: bold, italic: false, alignment: center ? 1 : 0) else { return }
            let inked = (0..<h).filter { y in (0..<w).contains { m[y * w + $0] > 127 } }
            let dy = inked.isEmpty ? 0 : (h - inked.first! - inked.last! - 1) / 2
            for y in 0..<h { for x in 0..<w where m[y * w + x] > 127 && y + dy >= 0 && y + dy < h { p[(t + y + dy) * an + l + x] = v } }
        }
        let t = Strings.current, navy = cube(0, 0, 2)
        // Window.
        box(9, 9, 311, 231, black); box(10, 10, 310, 230, gray); bevel(10, 10, 310, 230, white, shadow, 2)
        box(14, 14, 306, 30, navy); text("InsertDisc", 14, 14, 306, 30, white)
        box(16, 16, 28, 28, gray); bevel(16, 16, 28, 28, white, shadow, 1); box(19, 21, 25, 23, black)
        text(t.heading, 14, 36, 306, 54, black)
        // Steps.
        for (i, s) in [t.insert, t.click, t.choose].enumerated() {
            let y = 60 + 34 * i
            box(114, y + 6, 130, y + 22, navy); text(String(i + 1), 114, y + 6, 130, y + 22, white)
            text(s, 137, y - 2, 304, y + 30, black, bold: false, center: false)
        }
        // 40×40 disc scaled ×2, the same one as in the icon.
        for y in 0..<40 { for x in 0..<40 {
            let a = Double(x) - 19.5, b = Double(y) - 19.5, d = (a * a + b * b).squareRoot() * 0.8
            guard d < 15.5 else { continue }
            var v = black
            if d < 14.5 {
                v = 246
                // Reflections by slope: 20-35-50-65 and 110-125-140 degrees.
                let m = a == 0 ? 99 : b / a
                if d > 6.5, d < 13.5 {
                    if m > 0.364, m < 0.7 { v = cube(5, 5, 0) } else if m >= 0.7, m < 1.192 { v = cube(0, 5, 0) } else if m >= 1.192, m < 2.145 { v = cube(0, 5, 5) }
                    else if m > -2.747, m < -1.428 { v = cube(5, 0, 5) } else if m >= -1.428, m < -0.839 { v = white }
                }
            }
            if d < 5.5 { v = shadow }; if d < 4.5 { v = white }; if d < 2.5 { v = black }
            box(disc.x + x * 2, disc.y + y * 2, disc.x + 2 + x * 2, disc.y + 2 + y * 2, v)
        } }
        // Button.
        box(button.l - 1, button.t - 1, button.r + 1, button.b + 1, black); box(button.l, button.t, button.r, button.b, 246)
        bevel(button.l, button.t, button.r, button.b, pressed ? shadow : white, pressed ? white : shadow, 2)
        let push = pressed ? 1 : 0
        text(t.openButton, button.l, button.t + push, button.r, button.b + push, black)
        text(t.drag, 14, 203, 306, 223, cube(1, 1, 1), bold: false)
        // Scale ×2.
        var g = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w { g[y * w + x] = p[y / 2 * an + x / 2] } }
        return g
    }
}
