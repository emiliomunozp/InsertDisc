/// Start screen: an old-style gray window in chunky pixels (320×240 scaled ×2).
public enum StartScreen {
    public static let w = 640, h = 480
    private static let an = 320, al = 240
    private static let button = (l: 100, t: 166, r: 220, b: 192)
    /// The disc and the button do the same.
    public static func inButton(_ x: Int, _ y: Int) -> Bool {
        let a = x / 2, b = y / 2
        return (a >= button.l && a < button.r && b >= button.t && b < button.b) || (a >= 120 && a < 200 && b >= 56 && b < 136)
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
        func text(_ s: String, _ y0: Int, _ v: UInt8, bold: Bool = true) {
            guard let m = rasterizeText(s, an, 18, size: 12, bold: bold, italic: false, alignment: 1) else { return }
            for y in 0..<18 { for x in 0..<an where m[y * an + x] > 127 { p[(y0 + y) * an + x] = v } }
        }
        // Window.
        box(49, 19, 271, 211, black); box(50, 20, 270, 210, gray); bevel(50, 20, 270, 210, white, shadow, 2)
        box(54, 24, 266, 40, cube(0, 0, 2)); text("InsertDisc", 25, white)
        box(56, 26, 68, 38, gray); bevel(56, 26, 68, 38, white, shadow, 1); box(59, 31, 65, 33, black)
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
            box(120 + x * 2, 56 + y * 2, 122 + x * 2, 58 + y * 2, v)
        } }
        text(L("Insert an old game", "Inserta un juego antiguo"), 143, black, bold: false)
        // Button.
        box(button.l - 1, button.t - 1, button.r + 1, button.b + 1, black); box(button.l, button.t, button.r, button.b, 246)
        bevel(button.l, button.t, button.r, button.b, pressed ? shadow : white, pressed ? white : shadow, 2)
        text(L("Open...", "Abrir..."), button.t + 5 + (pressed ? 1 : 0), black)
        // Scale ×2.
        var g = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w { g[y * w + x] = p[y / 2 * an + x / 2] } }
        return g
    }
}
