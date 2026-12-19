import Foundation

/// A game running on its own thread. Used by both the macOS and Windows apps.
public final class Session {
    public let game: Game, player: Player
    private let end = DispatchSemaphore(value: 0)
    private var started = false

    public init(_ game: Game, audio: AudioOutput) {
        self.game = game
        player = Player(game: game, clock: RealClock()); player.audio = audio
    }
    /// `onFinish` receives true if the game quit by itself, false if the app stopped it.
    public func start(_ onFinish: @escaping (Bool) -> Void) {
        started = true
        let t = Thread { [self] in
            if player.launch() { player.run() }
            let byItself = !stoppedByApp
            end.signal()
            onFinish(byItself)
        }
        t.name = "engine"; t.stackSize = 8 << 20; t.qualityOfService = .userInteractive; t.start()
    }
    private let lock = NSLock()
    private var _stoppedByApp = false
    private var stoppedByApp: Bool { lock.lock(); defer { lock.unlock() }; return _stoppedByApp }
    public func halt() {
        guard started else { return }
        lock.lock(); _stoppedByApp = true; lock.unlock()
        player.halt(); _ = end.wait(timeout: .now() + 2)
        for c in 1...8 { player.audio?.stop(c) }
    }
}

/// Interface strings, in Spanish or English depending on the system.
public let inSpanish = Locale.preferredLanguages.first?.hasPrefix("es") ?? false
public func L(_ en: String, _ es: String) -> String { inSpanish ? es : en }

public func explain(_ e: Error) -> String {
    switch e as? Game.Failure {
    case .notDirector?: return L("This file is not a Macromedia Director game.", "Este archivo no es un juego de Macromedia Director.")
    case .version(let v)?: return L("This game was made with Director \(Game.version(v)). For now only Director 5 games can be opened.", "Este juego se hizo con Director \(Game.version(v)). De momento solo se abren los de Director 5.")
    case .noGameInFolder?: return L("There is no supported game in this folder. Choose the game's .EXE file.", "En esta carpeta no hay ningún juego compatible. Elige el archivo .EXE del juego.")
    default: return L("The file cannot be read.", "No se puede leer el archivo.")
    }
}
public let generalHelp = L("""
    Open the game's original .EXE file, from its folder or its CD. You can also drag it onto this window.

    If the game has no .EXE, open its first .DIR or .DXR movie.

    Only games made with Macromedia Director 5 can be opened, and some may not work properly yet.
    """, """
    Abre el archivo .EXE original del juego, desde su carpeta o su CD. También puedes arrastrarlo a esta ventana.

    Si el juego no tiene .EXE, abre su primera película .DIR o .DXR.

    Solo se abren juegos hechos con Macromedia Director 5, y puede que algunos todavía no funcionen bien.
    """)
