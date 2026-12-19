// Windows app: connects the engine to CWin32's window and sound.
import Foundation
import DirectorCore
import CWin32

final class Audio: AudioOutput {
    func play(_ c: Int, _ s: Sound) { s.samples.withUnsafeBufferPointer { rp_play(Int32(c), $0.baseAddress, Int32($0.count), s.hz, s.loop ? 1 : 0) } }
    func stop(_ c: Int) { rp_stop(Int32(c)) }
    func volume(_ c: Int, _ v: Float) { rp_volume(Int32(c), v) }
}
let audio = Audio()
let paletteBGR: [UInt32] = Palette.mac.map { UInt32($0.2) | UInt32($0.1) << 8 | UInt32($0.0) << 16 }
nonisolated(unsafe) var session: Session?

func present(_ p: [UInt8], _ w: Int, _ h: Int) { p.map { paletteBGR[Int($0)] }.withUnsafeBufferPointer { rp_present($0.baseAddress, Int32(w), Int32(h)) } }
func showStart(_ pressed: Bool = false) { present(StartScreen.draw(pressed: pressed), StartScreen.w, StartScreen.h) }

func openGame(_ path: String) {
    if path.isEmpty { showStart(); return }
    let game: Game
    do { game = try Game(opening: URL(fileURLWithPath: path)) } catch { if session == nil { showStart() }; rp_error(explain(error)); return }
    session?.halt()
    rp_clear(); rp_title(game.title)
    let s = Session(game, audio: audio), player = s.player
    session = s
    player.onPresent = present
    player.onPrint = { p, w, h in p.map { paletteBGR[Int($0)] }.withUnsafeBufferPointer { rp_print($0.baseAddress, Int32(w), Int32(h)) } }
    player.onCursor = { rp_cursor($0 == .hidden ? 1 : 0) }
    player.onBeep = { rp_beep() }
    s.start { if $0 { rp_close() } }
}

var cb = rp_callbacks(
    open: { openGame(String(cString: $0!)) },
    mouse: { kind, x, y in
        guard let player = session?.player else {
            let inside = StartScreen.inButton(Int(x), Int(y))
            if kind != 0 { showStart(kind == 1 && inside) }
            if kind == 2 && inside { rp_choose() }
            return
        }
        switch kind { case 1: player.post(.down(Int(x), Int(y))); case 2: player.post(.up(Int(x), Int(y))); default: player.move(Int(x), Int(y)) }
    },
    mods: { session?.player.modifiers(shift: $0 != 0, option: $1 != 0) },
    key: { session?.player.post(.key(String(cString: $0!))) })

func c(_ s: String) -> UnsafePointer<CChar> { UnsafePointer(strdup(s)) }   // they live as long as the app
var texts = rp_strings(
    game: c(L("&Game", "&Juego")), open: c(L("&Open…\tCtrl+O", "&Abrir…\tCtrl+O")), mute: c(L("&Mute\tCtrl+M", "&Silenciar\tCtrl+M")),
    full: c(L("&Full screen\tF11", "&Pantalla completa\tF11")), exit: c(L("E&xit", "Sa&lir")), help: c(L("&Help", "A&yuda")), how: c(L("How it works", "Cómo se usa")),
    helptext: c(generalHelp),
    filter: c(L("Director games (*.exe, *.dxr, *.dir)", "Juegos de Director (*.exe, *.dxr, *.dir)") + "|*.exe;*.dxr;*.dir|" + L("All files", "Todos los archivos") + "|*.*|"),
    cannot: c(L("This game cannot be opened", "No se puede abrir el juego")))
let initialPath = CommandLine.arguments.dropFirst().first
let code = initialPath.map { rp_run(&cb, &texts, $0) } ?? rp_run(&cb, &texts, nil)
session?.halt()
exit(code)
