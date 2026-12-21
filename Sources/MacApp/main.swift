import AppKit
import DirectorCore

let T = Strings.current

func makeImage(_ p: [UInt8], _ w: Int, _ h: Int, _ c: Colors = .mac) -> CGImage? {
    let paletteRGBA: [UInt32] = c.rgb.map { UInt32($0.0) | UInt32($0.1) << 8 | UInt32($0.2) << 16 | 0xff00_0000 }
    var px = [UInt32](repeating: 0, count: w * h)
    for i in 0..<min(px.count, p.count) { px[i] = paletteRGBA[Int(p[i])] }
    let d = px.withUnsafeBytes { Data($0) }
    guard let prov = CGDataProvider(data: d as CFData) else { return nil }
    return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: prov, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
}

final class StageView: NSView {
    weak var player: Player?
    var onDrop: ((URL) -> Void)?
    var onPress: ((Int, Int, Bool) -> Void)?   // only on the start screen
    private let canvas = CALayer()
    var gameCursor = Cursor.arrow { didSet { window?.invalidateCursorRects(for: self) } }
    private let noCursor = NSCursor(image: NSImage(size: NSSize(width: 16, height: 16)), hotSpot: .zero)
    private var shape: NSCursor {
        switch gameCursor {
        case .hidden: return noCursor
        case .cross: return .crosshair
        case .picture(let p) where p.points.count == 256: return drawn(p)
        default: return .arrow
        }
    }
    /// The game's own cursor, as big as the rest of its pixels.
    private func drawn(_ p: CursorPicture) -> NSCursor {
        let k = max(1, min(4, bounds.width / 640))
        let i = NSImage(size: NSSize(width: 16 * k, height: 16 * k), flipped: true) { _ in
            NSGraphicsContext.current?.shouldAntialias = false
            for (n, v) in p.points.enumerated() where v != 0 {
                (v == 1 ? NSColor.white : .black).setFill()
                NSRect(x: CGFloat(n % 16) * k, y: CGFloat(n / 16) * k, width: k, height: k).fill()
            }
            return true
        }
        return NSCursor(image: i, hotSpot: NSPoint(x: CGFloat(p.x) * k, y: CGFloat(p.y) * k))
    }
    private var width = 640.0, height = 480.0

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        wantsLayer = true
        layer!.backgroundColor = .black
        canvas.magnificationFilter = .nearest; canvas.minificationFilter = .linear
        canvas.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer!.addSublayer(canvas)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }

    private var area: CGRect {
        let e = min(bounds.width / width, bounds.height / height)
        return CGRect(x: ((bounds.width - width * e) / 2).rounded(), y: ((bounds.height - height * e) / 2).rounded(), width: width * e, height: height * e)
    }
    override func layout() { super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true); canvas.frame = area; CATransaction.commit() }
    func show(_ i: CGImage?) {
        canvas.contents = i
        if let i, Double(i.width) != width || Double(i.height) != height {
            width = Double(i.width); height = Double(i.height); needsLayout = true
            window?.contentAspectRatio = NSSize(width: width, height: height)
        }
    }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        guard let u = NSURL(from: s.draggingPasteboard) as URL? else { return false }
        DispatchQueue.main.async { self.onDrop?(u) }
        return true
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: shape) }

    private func point(_ e: NSEvent) -> (Int, Int) {
        let p = convert(e.locationInWindow, from: nil), z = area
        return (max(0, min(Int(width) - 1, Int((p.x - z.minX) * width / max(z.width, 1)))), max(0, min(Int(height) - 1, Int((p.y - z.minY) * height / max(z.height, 1)))))
    }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
        super.updateTrackingAreas()
    }
    private func mods(_ e: NSEvent) { player?.modifiers(shift: e.modifierFlags.contains(.shift), option: e.modifierFlags.contains(.option)) }
    override func mouseMoved(with e: NSEvent) { let p = point(e); player?.move(p.0, p.1) }
    override func mouseDragged(with e: NSEvent) { mouseMoved(with: e) }
    override func mouseDown(with e: NSEvent) { mods(e); let p = point(e); if let player { player.post(.down(p.0, p.1)) } else { onPress?(p.0, p.1, true) } }
    override func mouseUp(with e: NSEvent) { mods(e); let p = point(e); if let player { player.post(.up(p.0, p.1)) } else { onPress?(p.0, p.1, false) } }
    override func flagsChanged(with e: NSEvent) { mods(e) }
    override func keyDown(with e: NSEvent) { mods(e); if let c = e.characters, !c.isEmpty { player?.post(.key(c)) } }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let audio = Audio()
    private let saves = SaveMenu(language: Strings.language)
    private var session: Session?, pendingURL: URL?
    private var window: NSWindow!
    private let stageView = StageView()
    private let lock = NSLock()
    private var latest: ([UInt8], Int, Int, Colors)?
    private var pending = false
    /// Private copy: the app has the game inside, with its title and help.
    private let bundledGame = Bundle.main.resourceURL!.appendingPathComponent("Game")
    private let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "InsertDisc"
    private var hasBundledGame: Bool { FileManager.default.fileExists(atPath: bundledGame.path) }

    func application(_ a: NSApplication, open urls: [URL]) { if window == nil { pendingURL = urls.first } else if let u = urls.first { openGame(u) } }
    func applicationDidFinishLaunching(_ n: Notification) {
        let disp = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
        let e = max(1, min(2, min((disp.width - 40) / 640, (disp.height - 60) / 480)))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640 * e, height: 480 * e), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = appName; window.contentAspectRatio = NSSize(width: 4, height: 3); window.contentMinSize = NSSize(width: 480, height: 360)
        window.collectionBehavior = .fullScreenPrimary; window.backgroundColor = .black
        window.contentView = stageView; window.delegate = self; window.isReleasedWhenClosed = false
        window.center(); window.makeKeyAndOrderFront(nil); window.makeFirstResponder(stageView)
        stageView.onDrop = { [weak self] in self?.openGame($0) }
        stageView.onPress = { [weak self] x, y, down in
            let inside = StartScreen.inButton(x, y)
            self?.stageView.show(makeImage(StartScreen.draw(pressed: down && inside), StartScreen.w, StartScreen.h))
            if !down && inside { self?.choose(nil) }
        }
        if !hasBundledGame { stageView.show(makeImage(StartScreen.draw(), StartScreen.w, StartScreen.h)) }
        NSApp.activate(ignoringOtherApps: true)
        if hasBundledGame { openGame(bundledGame) } else if let u = pendingURL { openGame(u) }
    }
    @objc func choose(_ s: Any?) {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = true; p.prompt = T.openVerb
        p.message = T.openMessage
        p.beginSheetModal(for: window) { [self] r in if r == .OK, let u = p.url { DispatchQueue.main.async { self.openGame(u) } } }
    }
    private func openGame(_ u: URL) {
        let game: Game
        do { game = try Game(opening: u) } catch {
            let a = NSAlert(); a.messageText = T.cannotOpen.with(u.lastPathComponent); a.informativeText = explain(error)
            a.beginSheetModal(for: window); return
        }
        session?.halt()
        saves.window = window
        saves.folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "InsertDisc").appendingPathComponent("Saves").appendingPathComponent(game.title)
        let s = Session(game, audio: audio), player = s.player
        session = s; stageView.player = player
        lock.lock(); latest = nil; lock.unlock(); stageView.show(nil); stageView.gameCursor = .arrow
        if let r = Bundle.main.infoDictionary?["GameResume"] as? [String: String] { player.resumable.merge(r) { $1 } }
        window.title = hasBundledGame ? appName : game.title
        player.onPresent = { [weak self, weak player] p, w, h, c in
            guard let self else { return }
            lock.lock(); latest = (p, w, h, c); let ya = pending; pending = true; lock.unlock()
            if !ya { DispatchQueue.main.async { self.refresh(player) } }
        }
        saves.capture = { [weak player] done in if let player { player.save(done) } else { done(nil) } }
        saves.restore = { [weak player] d, done in if let player { player.load(saved: d, done) } else { done(false) } }
        saves.picture = { [weak self] in
            guard let self else { return nil }
            self.lock.lock(); let u = self.latest; self.lock.unlock()
            return u.flatMap { makeImage($0.0, $0.1, $0.2, $0.3) }
        }
        player.onCursor = { [weak self] c in DispatchQueue.main.async { guard let self else { return }; self.stageView.gameCursor = c } }
        player.onBeep = { DispatchQueue.main.async { NSSound.beep() } }
        player.onPrint = { [weak self] p, w, h, c in if let i = makeImage(p, w, h, c) { DispatchQueue.main.async { self?.printPage(i, w, h) } } }
        player.onMissing = { [weak self, weak player] n in DispatchQueue.main.async {
            guard let self, player === self.session?.player else { return }
            let a = NSAlert(); a.messageText = T.cannotOpen.with(game.title); a.informativeText = T.missing.with(n)
            a.beginSheetModal(for: self.window)
        } }
        player.onWarning = { NSLog("%@", $0) }
        s.start { byItself in if byItself { DispatchQueue.main.async { NSApp.terminate(nil) } } }
    }
    private func refresh(_ player: Player?) {
        lock.lock(); let u = latest; pending = false; lock.unlock()
        if player === session?.player, let (p, w, h, c) = u, let i = makeImage(p, w, h, c) { stageView.show(i) }
    }
    private func printPage(_ i: CGImage, _ w: Int, _ h: Int) {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.orientation = .landscape; info.horizontalPagination = .fit; info.verticalPagination = .fit
        let v = NSImageView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        v.image = NSImage(cgImage: i, size: NSSize(width: w, height: h))
        NSPrintOperation(view: v, printInfo: info).runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply { session?.player.stopped == false ? saves.quitting() : .terminateNow }
    func applicationWillTerminate(_ n: Notification) { session?.halt() }

    @objc func showHelp(_ s: Any?) {
        let a = NSAlert(); a.messageText = appName
        let info = Bundle.main.infoDictionary ?? [:]
        a.informativeText = (Strings.language == "es" ? info["GameHelpES"] : nil) as? String ?? info["GameHelp"] as? String ?? T.manual
        a.beginSheetModal(for: window)
    }
    @objc func silence(_ s: NSMenuItem) { audio.muted.toggle(); s.state = audio.muted ? .on : .off }

    func menu() -> NSMenu {
        let bar = NSMenu(), t = appName
        func menu(_ n: String, _ f: (NSMenu) -> Void) { let i = NSMenuItem(), m = NSMenu(title: n); f(m); i.submenu = m; bar.addItem(i) }
        menu(t) { m in
            m.addItem(withTitle: T.about.with(t), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
            m.addItem(.separator())
            m.addItem(withTitle: T.hide.with(t), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
            m.addItem(withTitle: T.quit.with(t), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        }
        menu(T.game) { m in
            if !hasBundledGame { m.addItem(withTitle: T.open, action: #selector(choose(_:)), keyEquivalent: "o").target = self }
            m.addItem(withTitle: T.mute, action: #selector(silence(_:)), keyEquivalent: "m").target = self
        }
        saves.add(to: bar)
        menu(T.view) { m in
            let i = m.addItem(withTitle: T.fullScreen, action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
            i.keyEquivalentModifierMask = [.command, .control]
        }
        menu(T.help) { m in m.addItem(withTitle: T.howTo, action: #selector(showHelp(_:)), keyEquivalent: "?").target = self }
        return bar
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let appDelegate = AppDelegate()
app.mainMenu = appDelegate.menu()
app.delegate = appDelegate
app.run()
