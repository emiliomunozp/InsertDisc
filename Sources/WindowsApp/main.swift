// App de Windows: une el motor con la ventana y el sonido de CWin32.
import Foundation
import DirectorCore
import CWin32

final class Audio: SalidaAudio {
    func tocar(_ c: Int, _ s: Sonido) { s.muestras.withUnsafeBufferPointer { rp_play(Int32(c), $0.baseAddress, Int32($0.count), s.hz, s.bucle ? 1 : 0) } }
    func parar(_ c: Int) { rp_stop(Int32(c)) }
    func volumen(_ c: Int, _ v: Float) { rp_volume(Int32(c), v) }
}
let audio = Audio()
let paletaBGR: [UInt32] = Paleta.mac.map { UInt32($0.2) | UInt32($0.1) << 8 | UInt32($0.0) << 16 }
nonisolated(unsafe) var sesion: Sesion?

func presentar(_ p: [UInt8], _ w: Int, _ h: Int) { p.map { paletaBGR[Int($0)] }.withUnsafeBufferPointer { rp_present($0.baseAddress, Int32(w), Int32(h)) } }
func portada(_ pulsado: Bool = false) { presentar(Portada.dibujar(pulsado: pulsado), Portada.w, Portada.h) }

func abrir(_ ruta: String) {
    if ruta.isEmpty { portada(); return }
    let juego: Juego
    do { juego = try Juego(abrir: URL(fileURLWithPath: ruta)) } catch { if sesion == nil { portada() }; rp_error(explicar(error)); return }
    sesion?.detener()
    rp_clear(); rp_title(juego.titulo)
    let s = Sesion(juego, audio: audio), j = s.j
    sesion = s
    j.alPresentar = presentar
    j.alImprimir = { p, w, h in p.map { paletaBGR[Int($0)] }.withUnsafeBufferPointer { rp_print($0.baseAddress, Int32(w), Int32(h)) } }
    j.alCursor = { rp_cursor($0 == .oculto ? 1 : 0) }
    j.alPitar = { rp_beep() }
    s.empezar { if $0 { rp_close() } }
}

var cb = rp_callbacks(
    open: { abrir(String(cString: $0!)) },
    mouse: { tipo, x, y in
        guard let j = sesion?.j else {
            let dentro = Portada.enBoton(Int(x), Int(y))
            if tipo != 0 { portada(tipo == 1 && dentro) }
            if tipo == 2 && dentro { rp_choose() }
            return
        }
        switch tipo { case 1: j.enviar(.baja(Int(x), Int(y))); case 2: j.enviar(.sube(Int(x), Int(y))); default: j.mover(Int(x), Int(y)) }
    },
    mods: { sesion?.j.modificadores(mayus: $0 != 0, opcion: $1 != 0) },
    key: { sesion?.j.enviar(.tecla(String(cString: $0!))) })

func c(_ s: String) -> UnsafePointer<CChar> { UnsafePointer(strdup(s)) }   // viven mientras viva la app
var textos = rp_strings(
    game: c(L("&Game", "&Juego")), open: c(L("&Open…\tCtrl+O", "&Abrir…\tCtrl+O")), mute: c(L("&Mute\tCtrl+M", "&Silenciar\tCtrl+M")),
    full: c(L("&Full screen\tF11", "&Pantalla completa\tF11")), exit: c(L("E&xit", "Sa&lir")), help: c(L("&Help", "A&yuda")), how: c(L("How it works", "Cómo se usa")),
    helptext: c(ayudaGeneral),
    filter: c(L("Director games (*.exe, *.dxr, *.dir)", "Juegos de Director (*.exe, *.dxr, *.dir)") + "|*.exe;*.dxr;*.dir|" + L("All files", "Todos los archivos") + "|*.*|"),
    cannot: c(L("This game cannot be opened", "No se puede abrir el juego")))
let inicial = CommandLine.arguments.dropFirst().first
let codigo = inicial.map { rp_run(&cb, &textos, $0) } ?? rp_run(&cb, &textos, nil)
sesion?.detener()
exit(codigo)
