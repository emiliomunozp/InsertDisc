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
