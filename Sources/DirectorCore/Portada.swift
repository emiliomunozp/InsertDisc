/// Pantalla de inicio: una ventana gris de las de antes, en píxeles gordos (320×240 ampliado ×2).
public enum Portada {
    public static let w = 640, h = 480
    private static let an = 320, al = 240
    private static let boton = (l: 100, t: 166, r: 220, b: 192)
    /// El disco y el botón hacen lo mismo.
    public static func enBoton(_ x: Int, _ y: Int) -> Bool {
        let a = x / 2, b = y / 2
        return (a >= boton.l && a < boton.r && b >= boton.t && b < boton.b) || (a >= 120 && a < 200 && b >= 56 && b < 136)
    }

    public static func dibujar(pulsado: Bool = false) -> [UInt8] {
        let blanco: UInt8 = 0, negro: UInt8 = 255, gris: UInt8 = 247, sombra: UInt8 = 250
        func cubo(_ r: Int, _ g: Int, _ b: Int) -> UInt8 { UInt8((5 - r) * 36 + (5 - g) * 6 + 5 - b) }
        var p = [UInt8](repeating: cubo(0, 3, 3), count: an * al)
        func caja(_ l: Int, _ t: Int, _ r: Int, _ b: Int, _ v: UInt8) { for y in t..<b { for x in l..<r { p[y * an + x] = v } } }
        func relieve(_ l: Int, _ t: Int, _ r: Int, _ b: Int, _ claro: UInt8, _ oscuro: UInt8, _ g: Int) {
            for i in 0..<g {
                caja(l + i, t + i, r - i, t + i + 1, claro); caja(l + i, t + i, l + i + 1, b - i, claro)
                caja(l + i, b - i - 1, r - i, b - i, oscuro); caja(r - i - 1, t + i, r - i, b - i, oscuro)
            }
        }
        func texto(_ s: String, _ y0: Int, _ v: UInt8, negrita: Bool = true) {
            guard let m = rasterizarTexto(s, an, 18, tam: 12, negrita: negrita, cursiva: false, alineacion: 1) else { return }
            for y in 0..<18 { for x in 0..<an where m[y * an + x] > 127 { p[(y0 + y) * an + x] = v } }
        }
        // Ventana.
        caja(49, 19, 271, 211, negro); caja(50, 20, 270, 210, gris); relieve(50, 20, 270, 210, blanco, sombra, 2)
        caja(54, 24, 266, 40, cubo(0, 0, 2)); texto("InsertDisc", 25, blanco)
        caja(56, 26, 68, 38, gris); relieve(56, 26, 68, 38, blanco, sombra, 1); caja(59, 31, 65, 33, negro)
        // Disco de 40×40, ampliado ×2: el mismo del icono.
        for y in 0..<40 { for x in 0..<40 {
            let a = Double(x) - 19.5, b = Double(y) - 19.5, d = (a * a + b * b).squareRoot() * 0.8
            guard d < 15.5 else { continue }
            var v = negro
            if d < 14.5 {
                v = 246
                // Reflejos por la pendiente del ángulo: 20-35-50-65 y 110-125-140 grados.
                let m = a == 0 ? 99 : b / a
                if d > 6.5, d < 13.5 {
                    if m > 0.364, m < 0.7 { v = cubo(5, 5, 0) } else if m >= 0.7, m < 1.192 { v = cubo(0, 5, 0) } else if m >= 1.192, m < 2.145 { v = cubo(0, 5, 5) }
                    else if m > -2.747, m < -1.428 { v = cubo(5, 0, 5) } else if m >= -1.428, m < -0.839 { v = blanco }
                }
            }
            if d < 5.5 { v = sombra }; if d < 4.5 { v = blanco }; if d < 2.5 { v = negro }
            caja(120 + x * 2, 56 + y * 2, 122 + x * 2, 58 + y * 2, v)
        } }
        texto(L("Insert an old game", "Inserta un juego antiguo"), 143, negro, negrita: false)
        // Botón.
        caja(boton.l - 1, boton.t - 1, boton.r + 1, boton.b + 1, negro); caja(boton.l, boton.t, boton.r, boton.b, 246)
        relieve(boton.l, boton.t, boton.r, boton.b, pulsado ? sombra : blanco, pulsado ? blanco : sombra, 2)
        texto(L("Open...", "Abrir..."), boton.t + 5 + (pulsado ? 1 : 0), negro)
        // Ampliación ×2.
        var g = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w { g[y * w + x] = p[y / 2 * an + x / 2] } }
        return g
    }
}
