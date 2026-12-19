// Banco de pruebas sin ventana: ejecuta un guion de órdenes con reloj virtual.
// uso: Pruebas <carpeta> <PELICULA> [orden ...]
//   t:SEG  espera   c:X,Y  clic   b:X,Y  pulsar   m:X,Y  mover   s:X,Y  soltar   k:TECLA
//   f:FICHERO.png  captura   d  volcado de sprites   g:NOMBRE  global   e:ETIQUETA  saltar   mayus:0/1
import Foundation
import DirectorCore

setvbuf(stdout, nil, _IOLBF, 4096)
let a = CommandLine.arguments
var imagen: ([UInt8], Int, Int) = ([], 0, 0)
guard a.count > 2 else { print("uso: Pruebas <carpeta> <PELICULA> [órdenes]\n     Pruebas <juego.exe> ABRIR [órdenes]"); exit(2) }
final class Nulo: SalidaAudio {
    func tocar(_ c: Int, _ s: Sonido) { if ProcessInfo.processInfo.environment["VER"] != nil { print("   ♪\(c) \(s.nombre) \(String(format: "%.1f", s.duracion))s") } }
    func parar(_ c: Int) {}
    func volumen(_ c: Int, _ v: Float) {}
}
if a[1] == "PORTADA" { imagen = (Portada.dibujar(), Portada.w, Portada.h); guardar(a[2]); exit(0) }
let reloj = RelojVirtual(), nulo = Nulo(), destino = URL(fileURLWithPath: a[1])
func preparar() -> Reproductor {
    guard a[2] == "ABRIR" else { return Reproductor(carpeta: destino, reloj: reloj) }
    do { return Reproductor(juego: try Juego(abrir: destino), reloj: reloj) } catch { print("no se puede abrir: \(error)"); exit(1) }
}
let j = preparar()
j.audio = nulo
j.alAvisar = { print("  ! \($0)") }
j.alPresentar = { imagen = ($0, $1, $2) }
j.alImprimir = { _, w, h in print("  impresión \(w)x\(h)") }

/// PNG de 8 bits con paleta y bloques sin comprimir: no necesita bibliotecas.
func guardar(_ ruta: String) {
    let (p, w, h) = imagen
    guard w > 0 else { return }
    func be(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: v >> (24 - 8 * UInt32($0))) } }
    func crc(_ d: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xffff_ffff
        for b in d { c ^= UInt32(b); for _ in 0..<8 { c = c & 1 != 0 ? 0xedb8_8320 ^ c >> 1 : c >> 1 } }
        return ~c
    }
    func trozo(_ t: String, _ d: [UInt8]) -> [UInt8] { let x = Array(t.utf8) + d; return be(UInt32(d.count)) + x + be(crc(x)) }
    var crudo = [UInt8](), z: [UInt8] = [0x78, 1]
    for y in 0..<h { crudo.append(0); crudo += p[(y * w)..<((y + 1) * w)] }
    for i in stride(from: 0, to: crudo.count, by: 65535) {
        let n = min(65535, crudo.count - i)
        z += [i + n == crudo.count ? 1 : 0, UInt8(n & 255), UInt8(n >> 8), UInt8(~n & 255), UInt8(~n >> 8 & 255)] + crudo[i..<(i + n)]
    }
    var a: UInt32 = 1, b: UInt32 = 0
    for v in crudo { a = (a + UInt32(v)) % 65521; b = (b + a) % 65521 }
    z += be(b << 16 | a)
    let png: [UInt8] = [0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10] + trozo("IHDR", be(UInt32(w)) + be(UInt32(h)) + [8, 3, 0, 0, 0])
        + trozo("PLTE", Paleta.mac.flatMap { [$0.0, $0.1, $0.2] }) + trozo("IDAT", z) + trozo("IEND", [])
    try? Data(png).write(to: URL(fileURLWithPath: ruta))
}
func esperar(_ s: Double) { let f = reloj.ahora + s; while reloj.ahora < f && !j.parar { conPiscina { j.paso() } } }
func xy(_ s: Substring) -> (Int, Int) { let q = s.split(separator: ",").map { Int($0)! }; return (q[0], q[1]) }

func clic(_ p: (Int, Int)) { j.mover(p.0, p.1); j.enviar(.baja(p.0, p.1)); esperar(0.15); j.enviar(.sube(p.0, p.1)); esperar(0.5) }
func arrastrar(_ p: (Int, Int), _ q: (Int, Int)) {
    j.mover(p.0, p.1); j.enviar(.baja(p.0, p.1)); esperar(0.4)
    for k in 1...5 { j.mover(p.0 + (q.0 - p.0) * k / 5, p.1 + (q.1 - p.1) * k / 5); esperar(0.15) }
    esperar(0.4); j.enviar(.sube(q.0, q.1)); esperar(0.5)
}
func n(_ g: String) -> Int { Int(j.global(g)) ?? -1 }
/// Gana un minijuego jugando con el ratón simulado; devuelve el resultado.
func ganar(_ juego: String) -> String {
    j.cargar(juego); esperar(20)
    switch juego.prefix(2) {
    case "PZ":
        for i in 26...41 {
            guard let p = j.puntoPulsable(i) else { return "pieza \(i) no pulsable" }
            arrastrar(p, (((i - 26) % 4 + 1) * 80 + 56, ((i - 26) / 4 + 1) * 80 + 40))
        }
        return n("gCount") == 16 ? "GANADO" : "colocadas \(n("gCount"))/16"
    case "HP":
        let inicio = n("gClickCount")
        for _ in 0..<3 { for i in 10...25 where j.sprite(i)?.visible == true { if let p = j.puntoPulsable(i) { clic(p); esperar(0.4) } } }
        return n("gClickCount") == 0 ? "GANADO" : "quedan \(n("gClickCount")) de \(inicio)"
    case "MP":
        let mazo = j.global("gDeck").dropFirst().dropLast().split(separator: ",").map { Int($0.split(separator: ":")[1].trimmingCharacters(in: .whitespaces))! }
        for v in 1...12 { for c in [v, v + 12] {
            let i = mazo.firstIndex(of: c)! + 10
            if j.sprite(i)?.visible == true, let p = j.puntoPulsable(i) { clic(p); esperar(1) }
        } }
        if n("gPairCount") < 13, let i = mazo.firstIndex(of: 25), let p = j.puntoPulsable(i + 10) { clic(p); esperar(1) }
        return n("gPairCount") == 13 ? "GANADO" : "parejas \(n("gPairCount"))/13"
    case "CT":
        for _ in 0..<150 where n("gCount") < 12 {
            if let i = (19...42).first(where: { if let s = j.sprite($0) { return s.visible && s.x0 < 400 && s.x0 > 60 && s.miembro >= 9 && s.miembro <= 20 }; return false }),
               let p = j.puntoPulsable(i), let s = j.sprite(i), let b = j.sprite((s.miembro - 9) / 3 + 1) {
                arrastrar(p, ((b.x0 + b.x1) / 2 + p.0 - (s.x0 + s.x1) / 2, (b.y0 + b.y1) / 2 + p.1 - (s.y0 + s.y1) / 2))
            }
            esperar(0.5)
            if j.cuadroActual > 5 { break }
        }
        return n("gCount") >= 12 ? "GANADO" : "clasificadas \(n("gCount"))/12"
    default: return "?"
    }
}

if a[2] == "GANAR" {
    for g in j.peliculas where ["PZGM", "HPGM", "HPKG", "MPGM", "CTGM"].contains(String(g.prefix(4))) && (a.count < 4 || g.hasPrefix(a[3])) {
        print(g, ganar(g), "c\(j.cuadroActual)")
        if a.count > 4 { guardar(a[4] + "/" + g.dropLast(4) + ".png") }
    }
} else if a[2] == "RASTREAR" {
    // Pulsa cada zona activa de cada escena y anota adónde lleva.
    for m in ["MAINSTR", "HMMAIN", "BEMAIN", "GRMAIN", "FRMAIN", "VTMAIN"] + j.peliculas.filter({ "EX,CL,PZ,HP,MP,CT".contains($0.prefix(2)) }).map({ String($0.dropLast(4)) }) {
        let etiqueta = m == "MAINSTR" ? "MAP" : nil
        for mayus in m.hasSuffix("MAIN") ? [false, true] : [false] {
            var destinos: [String] = []
            for i in 1...48 {
                j.modificadores(mayus: mayus, opcion: false)
                j.cargar(m); if let e = etiqueta { j.irA(e) }; esperar(1.5)
                guard let p = j.puntoPulsable(i) else { continue }
                let c0 = j.cuadroActual
                clic(p); esperar(1)
                let fin = j.nombrePelicula.dropLast(4) + (j.parar ? " FIN" : "")
                if fin != m { destinos.append("\(i)→\(fin)") } else if abs(j.cuadroActual - c0) > 8 { destinos.append("\(i):c\(j.cuadroActual)") }
            }
            print(m, mayus ? "(mayús)" : "", destinos.joined(separator: " "))
        }
    }
} else if a[2] == "TODAS" {
    // Carga y recorre cada película unos segundos para detectar fallos.
    for n in j.peliculas {
        j.cargar(n); esperar(6)
        print(n, "→", j.nombrePelicula, "c\(j.cuadroActual)")
        if a.count > 3 { guardar(a[3] + "/" + n.dropLast(4) + ".png") }
    }
} else {
    if a[2] == "ABRIR" { j.arrancar() } else { j.cargar(a[2]) }
    for o in a.dropFirst(3) {
        let p = o.split(separator: ":", maxSplits: 1), v = p.count > 1 ? p[1] : ""
        switch p[0] {
        case "t": esperar(Double(v)!)
        case "c": let (x, y) = xy(v); j.mover(x, y); j.enviar(.baja(x, y)); esperar(0.12); j.enviar(.sube(x, y)); esperar(0.12)
        case "b": let (x, y) = xy(v); j.enviar(.baja(x, y)); esperar(0.12)
        case "m": let (x, y) = xy(v); j.mover(x, y); esperar(0.15)
        case "s": let (x, y) = xy(v); j.enviar(.sube(x, y)); esperar(0.12)
        case "k": j.enviar(.tecla(v == "esp" ? " " : String(v))); esperar(0.1)
        case "f": guardar(String(v))
        case "d": print(j.volcado)
        case "g": print("  \(v) =", j.global(String(v)))
        case "e": j.irA(String(v)); esperar(0.1)
        case "mayus": j.modificadores(mayus: v == "1", opcion: false)
        default: print("orden desconocida", o)
        }
        print("\(o)  [\(String(format: "%.1f", reloj.ahora))s \(j.nombrePelicula) c\(j.cuadroActual)\(j.parar ? " FIN" : "")]")
    }
}
for (k, n) in j.avisos.sorted(by: { $0.value > $1.value }) { print("aviso ×\(n): \(k)") }
