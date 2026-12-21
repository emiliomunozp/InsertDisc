import Foundation
import Dispatch

public protocol Clock: AnyObject { var now: Double { get }; func sleep(_ s: Double) }
public final class RealClock: Clock {
    let t0 = DispatchTime.now().uptimeNanoseconds   // on Windows, systemUptime only ticks every 15 ms
    public init() {}
    public var now: Double { Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e9 }
    public func sleep(_ s: Double) { if s > 0 { Thread.sleep(forTimeInterval: s) } }
}
/// Simulated clock: tests run as fast as the CPU allows.
public final class VirtualClock: Clock {
    public private(set) var now = 0.0
    public init() {}
    /// Something to do at a given time, even in the middle of a handler: some wait for the mouse button to be released.
    public var alarm: (at: Double, action: () -> Void)?
    public func sleep(_ s: Double) { now += max(s, 0); if let a = alarm, now >= a.at { alarm = nil; a.action() } }
}

public protocol AudioOutput: AnyObject {
    func play(_ channel: Int, _ s: Sound)
    func stop(_ channel: Int)
    func volume(_ channel: Int, _ v: Float)
}

public enum Event { case down(Int, Int), up(Int, Int), key(String) }
public enum Cursor: Equatable {
    case arrow, hidden, busy, cross, picture(CursorPicture)
}
/// A cursor drawn by the game: 16×16 points, 0 transparent, 1 white and 2 black.
public struct CursorPicture: Equatable, Codable { public let points: [UInt8], x: Int, y: Int }

public final class Player {
    // Connections to the outside
    /// Pixels, width, height and the colors they refer to.
    public var onPresent: (([UInt8], Int, Int, Colors) -> Void)?
    public var onPrint: (([UInt8], Int, Int, Colors) -> Void)?
    public var onCursor: ((Cursor) -> Void)?
    public var onBeep: (() -> Void)?
    /// The game tried to go to a movie that is not there. Called once per movie.
    public var onMissing: ((String) -> Void)?
    private var missing = Set<String>()
    public var onWarning: ((String) -> Void)?
    public weak var audio: AudioOutput?
    public let clock: Clock

    private let files: [String: [URL]]
    private let folder: URL
    private let soundFiles: [String: [URL]], videoFiles: [String: [URL]]
    private var videos: [URL: VideoFile] = [:]
    private var fileSounds: [URL: Sound] = [:]
    /// Where "play done" goes back to.
    var plays: [(movie: String, frame: Int)] = []
    private var game: Game?
    private let lock = NSLock()
    private var queue: [Event] = []
    private var live = (x: 0, y: 0, button: false, shift: false, option: false)
    private var _stopped = false, loading = false
    public private(set) var warnings: [String: Int] = [:]

    private(set) var stage: Movie!
    var context: Movie!
    var windows: [MovieWindow] = []
    lazy var lingo = Interpreter(self)
    var pendingMovie: (Value, String)?
    var puppetTempo: Double?
    var sharedTexts: [Int: String] = [:]
    var timerStart = 0
    var key = ""
    var cursor = Cursor.arrow
    private var requests: [() -> Bool] = []   // see SavedGame.swift
    private var mouseIsDown = false, handlerStart = 0.0, ownsMouse = false
    private var pressOrigin: Movie?
    struct SoundState { var end = -1.0, level = 255, fadeIn = false, puppet = false, last = 0, fade: (Double, Double)?, source: String?, member: Int?, file: String? }
    var sounds = [SoundState](repeating: SoundState(), count: 9)
    var textCache: [String: (CastMember, Pixmap8)] = [:]

    public init(folder: URL, clock: Clock) {
        self.clock = clock; self.folder = folder
        var f: [String: [URL]] = [:], snd: [String: [URL]] = [:], vid: [String: [URL]] = [:], seen = 0
        if let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for case let u as URL in e {
                seen += 1
                if seen > 100_000 { break }   // the game is loose in a huge folder
                let x = u.pathExtension.uppercased()
                if x == "DXR" || x == "DIR" { f[u.deletingPathExtension().lastPathComponent.uppercased(), default: []].append(u) }
                if ["AIF", "AIFF", "WAV"].contains(x) { snd[u.lastPathComponent.uppercased(), default: []].append(u) }
                if x == "MOV" { vid[u.deletingPathExtension().lastPathComponent.uppercased(), default: []].append(u) }
                // Discs made on a Mac carry no extensions: the first bytes say what each file is.
                if x.isEmpty, !u.hasDirectoryPath, let h = try? FileHandle(forReadingFrom: u) {
                    let b = Bytes([UInt8](h.readData(ofLength: 12))), n = u.lastPathComponent.uppercased()
                    try? h.close()
                    if ["RIFX", "XFIR"].contains(b.tag(0)), ["MV93", "39VM"].contains(b.tag(8)) { f[n, default: []].append(u) }
                    else if b.tag(0) == "FORM" && b.tag(8).hasPrefix("AIF") || b.tag(0) == "RIFF" && b.tag(8) == "WAVE" { snd[n, default: []].append(u) }
                    else if ["moov", "mdat", "wide", "free", "skip"].contains(b.tag(4)) { vid[n, default: []].append(u) }
                }
            }
        }
        files = f; soundFiles = snd; videoFiles = vid
    }
    /// Prepares a game chosen by the user; `launch` starts its first movie.
    public convenience init(game: Game, clock: Clock) { self.init(folder: game.folder, clock: clock); self.game = game }
    @discardableResult
    public func launch() -> Bool { game.map { load($0.name) } ?? false }

    // MARK: Public API (thread-safe)

    public var stopped: Bool { lock.lock(); defer { lock.unlock() }; return _stopped }
    /// The scripts must end now: the app closes, or another state is about to replace this one.
    var interrupted: Bool { lock.lock(); defer { lock.unlock() }; return _stopped || loading }
    public func halt() { lock.lock(); _stopped = true; lock.unlock() }
    public func move(_ x: Int, _ y: Int) { lock.lock(); live.x = x; live.y = y; lock.unlock() }
    public func modifiers(shift: Bool, option: Bool) { lock.lock(); live.shift = shift; live.option = option; lock.unlock() }
    public func post(_ e: Event) {
        lock.lock(); defer { lock.unlock() }
        switch e {
        case .down(let x, let y): live.x = x; live.y = y; live.button = true
        case .up(let x, let y): live.x = x; live.y = y; live.button = false
        case .key: break
        }
        queue.append(e)
    }
    public var movieName: String { stage?.name ?? "" }
    public var currentFrame: Int { stage?.current ?? 0 }
    public var labels: [(frame: Int, name: String)] { stage?.labels ?? [] }
    public func goTo(_ label: String) { if let c = stage.frame(.text(label)) { stage.jump = c } }
    public var frameCount: Int { stage?.score.frames.count ?? 0 }
    /// Draws one frame of the score as it is, running no scripts.
    public func show(frame: Int) { stage.current = frame; stage.loadSprites(); stage.draw(); present() }
    public func goTo(frame: Int) { stage.jump = frame }
    public func goTo(movie: String) { pendingMovie = (.int(1), movie) }
    public var movies: [String] { files.values.flatMap { $0 }.map { $0.lastPathComponent.uppercased() }.sorted() }
    public func global(_ n: String) -> String { lingo.globals[n.lowercased()]?.string ?? "" }
    public var dump: String {
        ([stage] + windows.compactMap { $0.isOpen ? $0.movie : nil }).compactMap { $0 }.map { p in
            "\(p.name) c\(p.current) " + p.channels.enumerated().filter { $0.1.d.member != 0 }.map { i, c in
                let r = p.rectOf(c.d) ?? Rect()
                let a = c.d.script != 0 || p.script(c.d.member) != nil
                return "\n  \(i + 1)\(c.puppet ? "P" : "")\(c.visible ? "" : " hidden")\(a ? " *" : "") m\(c.d.member) \(p.cast[c.d.member].map { "\($0.kind) '\($0.name)'" } ?? "?") ink\(c.d.ink) [\(r.l),\(r.t),\(r.r),\(r.b)] fg\(c.d.fg) bg\(c.d.bg) g\(c.d.script)"
            }.joined()
        }.joined(separator: "\n")
    }

    // Helpers for the automated tests.
    public var ignoresQuit = false
    public func quiet() { for c in 0..<sounds.count { silence(c); sounds[c].puppet = false } }
    /// The videos on the stage: name, second and whether it is moving.
    public var playing: [String] { stage.channels.compactMap { c in c.video.map { "\(stage.cast[$0.member]?.name ?? "?") \(String(format: "%.1f", $0.time(clock.now)))\($0.isPlaying(clock.now) ? " ▶" : "")" } } }
    /// Every use of each ink in the score, film loops included: "ink member" -> first frame.
    public var inkUses: [String: Int] {
        var r: [String: Int] = [:]
        func note(_ s: SpriteData, _ f: Int) { if s.member != 0, let m = stage.cast[s.member], m.kind == .bitmap { let k = "\(s.ink) \(s.member) \(s.fg) \(s.bg) \(m.pixmap?.oneBit == true ? 1 : 8)"; if r[k] == nil { r[k] = f } } }
        for (i, f) in stage.score.frames.enumerated() { for s in f.sprites { note(s, i + 1) } }
        for m in stage.cast.values { for f in m.loop?.frames ?? [] { for s in f.sprites { note(s, -m.num) } } }
        return r
    }
    /// Bitmaps drawn opaque right now although their edge is mostly white: "member ink rect".
    public var whiteBoxes: [String] {
        stage.channels.compactMap { c in
            guard c.visible, c.d.member != 0, let m = stage.cast[c.d.member], let r = stage.rectOf(c.d), r.w > 8, r.h > 8 else { return nil }
            guard m.kind == .bitmap, let p = m.pixmap, r.w < stage.w || r.h < stage.h else { return nil }
            let light = stage.colors.rgb.enumerated().map { $1.0 > 225 && $1.1 > 225 && $1.2 > 225 && (c.d.ink == 0 || $0 != 0) }
            var n = 0
            for x in 0..<p.w { n += (light[Int(p.px[x])] ? 1 : 0) + (light[Int(p.px[(p.h - 1) * p.w + x])] ? 1 : 0) }
            for y in 0..<p.h { n += (light[Int(p.px[y * p.w])] ? 1 : 0) + (light[Int(p.px[y * p.w + p.w - 1])] ? 1 : 0) }
            return n * 3 > 2 * (p.w + p.h) ? "m\(m.num) '\(m.name)' ink\(c.d.ink) [\(r.l),\(r.t),\(r.r),\(r.b)]\(c.puppet ? " P" : "")" : nil
        }
    }
    /// Every bitmap of the movie: number, name, size, depth and the palette it asks for.
    public var bitmaps: [String] {
        stage.cast.values.filter { $0.kind == .bitmap }.sorted { $0.num < $1.num }.map { m in
            "\(m.num)\t\(m.name)\t\(m.rect.w)x\(m.rect.h)\tbits\(m.spec.u16(0) & 0x8000 != 0 ? m.spec.u8(23) : 1)\tclut\(m.spec.count >= 28 ? "\(m.spec.i16(24)):\(m.spec.i16(26))" : "\(m.spec.count >= 26 ? m.spec.i16(24) : 0)")"
        } + stage.cast.values.filter { $0.kind == .palette }.map { "PALETTE \($0.num) \($0.name)" }
    }
    public func sprite(_ n: Int) -> (member: Int, visible: Bool, x0: Int, y0: Int, x1: Int, y1: Int)? {
        guard let c = stage.channel(n), let r = stage.rectOf(c.d) else { return nil }
        return (c.d.member, c.visible, r.l, r.t, r.r, r.b)
    }
    /// A point on the stage where a click reaches sprite `n`.
    public func clickablePoint(_ n: Int) -> (Int, Int)? {
        guard let s = sprite(n) else { return nil }
        var best: (Int, (Int, Int))?
        for y in stride(from: max(0, s.y0), to: min(s.y1, stage.h), by: 3) { for x in stride(from: max(0, s.x0), to: min(s.x1, stage.w), by: 3) where stage.activeSpriteAt(x, y) == n {
            let d = abs(x - (s.x0 + s.x1) / 2) + abs(y - (s.y0 + s.y1) / 2)
            if d < best?.0 ?? .max { best = (d, (x, y)) }
        } }
        return best?.1
    }

    /// Every picture of every video in RGB, to compare them with those of another decoder.
    public func eachVideo(_ f: (URL, Int, Int, Double, Double, [UInt8]) -> Void) {
        for u in videoFiles.values.flatMap({ $0 }).sorted(by: { $0.path < $1.path }) {
            guard let d = try? Data(contentsOf: u), let v = VideoFile([UInt8](d), name: "") else { print("unreadable \(u.path)"); continue }
            let q = VideoDecoder(v)
            var o: [UInt8] = []
            for p in v.pictures.indices { q.go(to: p); for i in q.px { let c = v.colors.rgb[Int(i)]; o.append(c.0); o.append(c.1); o.append(c.2) } }
            f(u, v.w, v.h, v.duration, v.sound?.duration ?? 0, o)
        }
    }

    func warn(_ s: String) {
        warnings[s, default: 0] += 1
        if warnings[s] == 1 { onWarning?("[\(context?.name ?? "") c\(context?.current ?? 0)] \(s)") }
    }

    // MARK: Main loop

    @discardableResult
    public func load(_ name: String) -> Bool { openOnStage(.int(1), name) }

    func read(_ name: String) -> Movie? { let m = find(name); m?.source = name; return m }
    private func find(_ name: String) -> Movie? {
        if let g = game, name == g.name, let p = Movie(name: g.name, data: g.data, base: g.base, player: self) { return p }
        // Paths may be Windows or Mac style; the extension is optional.
        let path = name.uppercased().split(whereSeparator: { "\\:/".contains($0) }).map(String.init)
        var n = path.last ?? ""
        for x in [".DXR", ".DIR"] where n.hasSuffix(x) { n = String(n.dropLast(4)) }
        // If a name is repeated, the one sharing most folders with the requested path wins.
        func sharedFolders(_ u: URL) -> Int { zip(u.deletingLastPathComponent().pathComponents.reversed(), path.dropLast().reversed()).prefix { $0.uppercased() == $1 }.count }
        guard let u = files[n]?.max(by: { sharedFolders($0) < sharedFolders($1) }), let d = try? Data(contentsOf: u),
              let p = Movie(name: u.lastPathComponent.uppercased(), data: [UInt8](d), shared: sharedCast(u), player: self) else {
            warn("cannot open movie “\(name)”"); return nil
        }
        p.folder = u.deletingLastPathComponent().lastPathComponent
        return p
    }
    private func sharedCast(_ u: URL) -> RIFXFile? {
        let folder = u.deletingLastPathComponent().path
        return files["SHARED"]?.first { $0 != u && $0.deletingLastPathComponent().path == folder }.flatMap { try? Data(contentsOf: $0) }.flatMap { RIFXFile([UInt8]($0)) }
    }
    /// Text file in the folder of the game, for the FileIO extension.
    func textFile(_ name: String) -> TextFile? {
        let n = name.split(whereSeparator: { "\\:/".contains($0) }).last.map { $0.lowercased() } ?? ""
        let u = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?.first { $0.lastPathComponent.lowercased() == n }
        return u.flatMap { try? Data(contentsOf: $0) }.map { TextFile([UInt8]($0)) }
    }
    /// A sound the game keeps as a loose file, preferably next to the running movie.
    func fileSound(_ name: String) -> Sound? {
        let path = name.uppercased().split(whereSeparator: { "\\:/".contains($0) }).map(String.init)
        guard let list = soundFiles[path.last ?? ""] else { return nil }
        let here = (path.dropLast().last ?? context.folder).uppercased()
        let u = list.first { $0.deletingLastPathComponent().lastPathComponent.uppercased() == here } ?? list[0]
        if let s = fileSounds[u] { return s }
        guard let d = try? Data(contentsOf: u), let s = Sound(file: [UInt8](d), name: u.lastPathComponent) else { return nil }
        if fileSounds.count > 12 { fileSounds.removeAll() }
        fileSounds[u] = s
        return s
    }
    /// Videos are loose files too.
    func fileVideo(_ name: String) -> VideoFile? {
        let path = name.uppercased().split(whereSeparator: { "\\:/".contains($0) }).map(String.init)
        guard let u = videoFiles[path.last ?? ""]?.first else { warn("video “\(name)” not found"); return nil }
        if let v = videos[u] { return v }
        guard let d = try? Data(contentsOf: u), let v = VideoFile([UInt8](d), name: u.lastPathComponent) else { warn("video “\(name)” unreadable"); return nil }
        if videos.count > 4 { videos.removeAll() }
        videos[u] = v
        return v
    }
    /// Channel 0 is not one of the game's: it is the voice of the videos.
    func playVideo(_ v: VideoState, from t: Double) {
        guard let s = v.decoder.file.sound?.tail(from: t) else { silence(0); return }
        start(0, s)
    }
    func setLevel(_ c: Int, _ v: Int) {
        guard sounds.indices.contains(c) else { return }
        sounds[c].level = max(0, min(255, v)); audio?.volume(c, Float(sounds[c].level) / 255)
    }
    func replace(stage p: Movie, windows w: [MovieWindow]) {
        stage?.stopVideos(); windows.forEach { $0.isOpen = false; $0.movie = nil }
        windows = w; stage = p; context = p; pressOrigin = nil; mouseIsDown = false; pendingMovie = nil; textCache.removeAll()
        lock.lock(); queue.removeAll(); live.button = false; lock.unlock()
    }
    func ask(interrupting i: Bool = false, _ r: @escaping () -> Bool) { lock.lock(); requests.append(r); if i { loading = true }; lock.unlock() }
    private func openOnStage(_ position: Value, _ name: String) -> Bool {
        if let e = stage { context = e; e.send("stopmovie") }
        pendingMovie = nil
        guard let p = read(name) else { return false }
        for v in windows { v.isOpen = false; v.movie = nil }
        stage?.stopVideos()
        for c in 1...2 { sounds[c].puppet = false; sounds[c].last = 0; if sounds[c].end == .infinity { silence(c) } }
        textCache.removeAll()
        // Keep the previous image in case the first frame has a transition.
        if let e = stage, e.w == p.w, e.h == p.h { p.inherit(e) }
        stage = p; context = p; pressOrigin = nil
        p.begin(at: p.frame(position) ?? 1)
        return true
    }

    private func attend() {
        lock.lock(); let r = requests; requests = []; loading = false; lock.unlock()
        let later = r.filter { !$0() }
        if !later.isEmpty { lock.lock(); requests = later + requests; lock.unlock() }
    }
    /// Movies that are played inside one handler that never ends, and the handler that carries on with the game
    /// from its globals and sprites. Without it nothing could be saved in them.
    /// These are the ones known so far (Hamsterland); an app with its own game inside can name others.
    public var resumable = ["BUILDSP": "playGame", "BUILDEN": "playGame", "TRAWLSP": "playGame", "TRAWLEN": "playGame", "CANNEDSP": "Init", "CANNEDEN": "Init"]
    var resuming: String?, resumePoint: String?

    /// Runs one step of the loop. The engine thread calls it continuously.
    public func step() {
        handlerStart = clock.now; ownsMouse = false
        guard stage != nil else { return }
        attend()
        if let n = resuming { resuming = nil; if let m = stage.globalHandler(n) { _ = lingo.execute(m, []) } }
        while let e = nextEvent() { handle(e); if pendingMovie != nil { break } }
        if let (d, n) = pendingMovie { 
            if !openOnStage(d, n) {
                pendingMovie = nil
                if missing.insert(n).inserted { onMissing?(n) }
                clock.sleep(0.05)   // some games keep asking for it
            }
            return
        }
        updateFades()
        var done = stage.advance()
        for v in windows where v.isOpen && pendingMovie == nil { if v.movie?.advance() == true { done = true } }
        if !done {
            let t = ([stage] + windows.map { $0.isOpen ? $0.movie : nil }).compactMap { $0?.nextTime }.min()! - clock.now
            if stage.drag != nil || stage.videosMoved() { updateStage() }
            clock.sleep(max(0.001, min(t, 0.004)))
        }
    }
    public func run() { while !stopped { withPool { step() } } }

    private func nextEvent() -> Event? { lock.lock(); defer { lock.unlock() }; return queue.isEmpty ? nil : queue.removeFirst() }

    private func movieAt(_ x: Int, _ y: Int) -> (Movie, Int, Int) {
        for v in windows.reversed() where v.isOpen {
            if let p = v.movie, v.rect.contains(x, y) { return (p, x - v.rect.l, y - v.rect.t) }
        }
        return (stage, x, y)
    }
    /// The mouse button, as a script sees it. Some games live inside one handler that never ends and read the
    /// mouse by themselves: they take the presses from the queue, one change at a time so that none is missed.
    private func isPressed() -> Bool {
        if clock.now - handlerStart > 0.5, pendingMovie == nil, let n = resumable[stage.name]?.lowercased(), lingo.running.contains(n) {
            lock.lock(); let some = !requests.isEmpty && !loading; lock.unlock()
            if some { resumePoint = n; attend(); resumePoint = nil }
        }
        if !ownsMouse, clock.now - handlerStart > 0.5 {
            // A handler started by a press leaves the release for the usual mouseUp, unless there are more presses.
            lock.lock(); let more = queue.contains { if case .down = $0 { return true }; return false }; lock.unlock()
            ownsMouse = !mouseIsDown || more
        }
        if ownsMouse {
            lock.lock(); defer { lock.unlock() }
            guard let i = queue.firstIndex(where: { if case .key = $0 { return false }; return true }) else { return mouseIsDown }
            if case .down = queue.remove(at: i) { mouseIsDown = true } else { mouseIsDown = false }
            return mouseIsDown
        }
        return mouseIsDown && snapshot.button
    }
    private func handle(_ e: Event) {
        switch e {
        case .down(let x, let y):
            mouseIsDown = true
            let (p, a, b) = movieAt(x, y)
            pressOrigin = p
            if p.waitsForClick { p.waitsForClick = false; p.nextTime = 0 }
            let s = p.activeSpriteAt(a, b)
            p.clickOn = s; p.clickLoc = (a, b)
            p.send("mousedown", sprite: s)
            if let c = p.channel(s), c.d.moveable { p.drag = (s, a - c.d.x, b - c.d.y) }
        case .up(let x, let y):
            mouseIsDown = false
            let (p, a, b) = movieAt(x, y)
            if pressOrigin?.drag != nil { pressOrigin?.moveDragged(); pressOrigin?.drag = nil }
            p.send("mouseup", sprite: p.activeSpriteAt(a, b))
        case .key(let t):
            key = t; stage.send("keydown")
        }
    }

    // MARK: Stage

    private var shown: (pixels: [UInt8], colors: Colors)?, last: (stage: Movie, revision: Int, colors: Colors)?
    func present() {
        guard let f = onPresent else { return }
        // Many games redraw all the time, or wait in a loop: nothing to do if nothing has been drawn since.
        let alone = !windows.contains { $0.isOpen }
        if alone, let l = last, l.stage === stage, l.revision == stage.revision, l.colors === stage.colors { return }
        last = alone ? (stage, stage.revision, stage.colors) : nil
        var b = stage.buffer
        for v in windows where v.isOpen {
            guard let p = v.movie, let z = v.rect.intersection(Rect(l: 0, t: 0, r: stage.w, b: stage.h)) else { continue }
            for y in z.t..<z.b where y - v.rect.t < p.h {
                for x in z.l..<z.r where x - v.rect.l < p.w { b[y * stage.w + x] = p.buffer[(y - v.rect.t) * p.w + x - v.rect.l] }
            }
        }
        // Show only what changed.
        if let o = shown, o.colors === stage.colors, o.pixels == b { return }
        shown = (b, stage.colors)
        f(b, stage.w, stage.h, stage.colors)
    }
    func updateStage() {
        if let k = puppetEffect, context === stage {
            puppetEffect = nil
            let old = stage.buffer
            stage.draw(); transition(from: old, in: stage, ms: k.ms, block: k.block, kind: k.kind)
            return
        }
        _ = context.videosMoved()
        context.draw(); if context !== stage { stage.draw() }; present()
    }
    private var puppetEffect: (kind: Int, ms: Int, block: Int)?   // for the next change of the stage

    func transition(from old: [UInt8], in p: Movie, ms: Int, block: Int, kind: Int = 0) {
        let dur = ms == 0 ? 0.25 : Double(ms) / 1000, new = p.buffer, t = max(block, 1)
        let cols = (p.w + t - 1) / t, rows = (p.h + t - 1) / t
        var order = Array(0..<cols * rows).shuffled()
        if kind == 9 || kind == 10 {
            // A rectangle growing from the center (9) or closing in from the edges (10).
            let far = order.map { (q: Int) -> Double in max(abs(Double(q % cols) + 0.5 - Double(cols) / 2) / Double(cols), abs(Double(q / cols) + 0.5 - Double(rows) / 2) / Double(rows)) }
            order = zip(order, far).sorted { kind == 9 ? $0.1 < $1.1 : $0.1 > $1.1 }.map(\.0)
        }
        if kind == 27 || kind == 28 {
            // Whole rows, or columns, in any order.
            let lines = Array(0..<(kind == 27 ? rows : cols)).shuffled()
            order = lines.flatMap { l in kind == 27 ? (0..<cols).map { l * cols + $0 } : (0..<rows).map { $0 * cols + l } }
        }
        let start = clock.now
        if kind == 15 {
            // The old picture leaves upwards.
            while clock.now < start + dur && !stopped {
                let up = min(p.h, Int(Double(p.h) * (clock.now - start) / dur)) * p.w
                p.buffer = Array(old[up...]) + new[(p.w * p.h - up)...]
                present(); clock.sleep(0.02)
            }
            order = []
        }
        var done = 0
        p.buffer = old
        while done < order.count && !stopped {
            let goal = min(order.count, Int(Double(order.count) * (clock.now - start + 0.03) / dur))
            while done < goal {
                let q = order[done], x0 = q % cols * t, y0 = q / cols * t
                for y in y0..<min(y0 + t, p.h) { for x in x0..<min(x0 + t, p.w) { p.buffer[y * p.w + x] = new[y * p.w + x] } }
                done += 1
            }
            present(); clock.sleep(0.025)
        }
        p.buffer = new
    }

    // MARK: Sound

    func isBusy(_ c: Int) -> Bool { sounds.indices.contains(c) && sounds[c].end > clock.now }
    func silence(_ c: Int) {
        guard sounds.indices.contains(c) else { return }
        sounds[c].end = -1; sounds[c].fade = nil; audio?.stop(c)
    }
    func play(_ c: Int, _ m: CastMember) {
        guard let s = m.sound ?? fileSound(m.name) else { warn("sound \(m.num) unreadable"); return }
        start(c, s)
        sounds[c].source = m.movie?.source; sounds[c].member = m.num
    }
    @discardableResult
    func play(_ c: Int, file n: String) -> Bool {
        guard let s = fileSound(n) else { return false }
        start(c, s); sounds[c].file = n
        return true
    }
    private func start(_ c: Int, _ s: Sound) {
        sounds[c].end = s.loop ? .infinity : clock.now + s.duration
        if !sounds[c].fadeIn { sounds[c].fade = nil }
        sounds[c].source = nil; sounds[c].member = nil; sounds[c].file = nil
        audio?.play(c, s); audio?.volume(c, sounds[c].fadeIn ? 0 : Float(sounds[c].level) / 255)
    }
    func scoreSound(_ c: Int, _ n: Int, _ p: Movie) {
        let changed = sounds[c].last != n
        sounds[c].last = n
        guard changed, !sounds[c].puppet else { return }
        if n == 0 { silence(c) } else if let m = p.sound(.int(n)) { play(c, m) }
    }
    private func updateFades() {
        for c in 1..<sounds.count {
            guard let (a, b) = sounds[c].fade else { continue }
            let q = (clock.now - a) / max(b - a, 0.001)
            let full = Float(sounds[c].level) / 255
            if sounds[c].fadeIn { audio?.volume(c, full * Float(min(1, q))); if q >= 1 { sounds[c].fade = nil; sounds[c].fadeIn = false } }
            else if q >= 1 { silence(c) } else { audio?.volume(c, full * Float(1 - q)) }
        }
    }

    // MARK: Services for Lingo

    var ticks: Int { Int(clock.now * 60) }
    private var snapshot: (x: Int, y: Int, button: Bool, shift: Bool, option: Bool) { lock.lock(); defer { lock.unlock() }; return live }
    func mouse(in p: Movie) -> (Int, Int) {
        let v = snapshot
        if let q = p.window { return (v.x - q.rect.l, v.y - q.rect.t) }
        return (v.x, v.y)
    }
    private var laps = 0
    func heartbeat() { laps += 1; if laps & 63 == 0 { clock.sleep(0.0005) } }

    func globalProp(_ n: String, _ a: [Value]) -> Value {
        switch n {
        case "clickon": return .int(context.clickOn)
        case "frame": return .int(context.d4 ? context.jump ?? context.current : context.current)   // Director 4 scripts count on "go" moving at once
        case "clickloc": return .list(ValueList([.int(context.clickLoc.0), .int(context.clickLoc.1)]))
        case "mousecast": let (x, y) = mouse(in: context); return .int(context.memberAt(x, y))
        case "freebytes", "freeblock": return .int(64_000_000)
        case "quicktimepresent": return .int(1)
        case "time": let c = Calendar.current.dateComponents([.hour, .minute], from: Date()); return .text(String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0))
        case "ticks": return .int(ticks)
        case "timer": return .int(ticks - timerStart)
        case "stilldown": return .bool(snapshot.button)
        case "shiftdown": return .bool(snapshot.shift)
        case "optiondown": return .bool(snapshot.option)
        case "mousev": return .int(mouse(in: context).1)
        case "mouseh": return .int(mouse(in: context).0)
        case "mousedown": return .bool(isPressed())
        case "mouseup": return .bool(!isPressed())
        case "machinetype": return .int(256)
        case "pathname": return .text("")
        case "stageleft", "stagetop": return .int(0)
        case "stageright": return .int(stage.w)
        case "stagebottom": return .int(stage.h)
        case "key": return .text(key)
        default: warn("the \(n) not implemented"); return .int(0)
        }
    }
    func getProp(_ o: Value, _ n: String) -> Value {
        switch o {
        case .member(let i, let p):
            guard let m = p.cast[i] else { return .empty }
            switch n { case "text": return .text(m.text); case "name": return .text(m.name); case "number": return .int(i)
            case "width": return .int(m.rect.w); case "height": return .int(m.rect.h)
            case "rect": return .list(ValueList([m.rect.l, m.rect.t, m.rect.r, m.rect.b].map { .int($0) }))
            case "loaded": return .int(0)
            case "casttype": return .symbol(m.kind == .video ? "digitalVideo" : "\(m.kind)")
            case "regpoint": return .list(ValueList([.int(m.regX), .int(m.regY)]))
            default: break }
        case .object(let x): return x.props[n] ?? .empty
        default: break
        }
        warn("get .\(n) not implemented"); return .empty
    }
    func setProp(_ o: Value, _ n: String, _ v: Value) {
        switch (o, n) {
        case (.member(let i, let p), "text"): p.cast[i]?.text = v.string
        case (.member(let i, let p), "scripttext"): p.cast[i]?.scriptDisabled = true
        case (.member(let i, let p), "regpoint"): if let m = p.cast[i], case .list(let l) = v, l.v.count > 1 { m.regX = l.v[0].intValue; m.regY = l.v[1].intValue; m.moved = true }
        case (.window(let w), "rect"): if case .list(let l) = v, l.v.count == 4 { w.rect = Rect(l: l.v[0].intValue, t: l.v[1].intValue, r: l.v[2].intValue, b: l.v[3].intValue) }
        case (.window(let w), "filename"):
            w.file = v.string
            // Ozzie's World lacks page 9 of the beach coloring book: use page 0 instead.
            if let p = read(v.string) ?? read(String(v.string.dropLast()) + "0") { p.window = w; w.movie = p }
        case (.window, "windowtype"), (.window, "modal"), (.stage, "modal"): break
        case (.object(let x), _): x.props[n] = v
        default: warn("set .\(n) not implemented")
        }
    }

    private func keyIndex(_ p: PropertyList, _ k: Value) -> Int? { p.k.firstIndex { $0.equals(k) } }

    func function(_ n: String, _ a: [Value]) -> Value {
        let first = a.first ?? .empty, second = a.count > 1 ? a[1] : .empty
        switch n {
        case "go":
            if a.count > 1 {
                if let v = context.window { if let p = read(second.string) { p.window = v; v.movie = p; p.begin(at: p.frame(first) ?? 1) } }
                else { pendingMovie = (first, second.string) }
            } else if let c = context.frame(first) { context.jump = c } else { warn("label “\(first.string)” not found") }
        case "play":
            // "play done" arrives without arguments. From a mouse script it returns to the same frame; from a frame script, to the next.
            if a.isEmpty {
                guard let r = plays.popLast() else { break }
                if r.movie == context.source { context.jump = r.frame } else { pendingMovie = (.int(r.frame), r.movie) }
            } else {
                plays.append((context.source, context.current + (context.inFrameScript ? 1 : 0)))
                if plays.count > 50 { plays.removeFirst() }
                return function("go", a)
            }
        case "puppetsound":
            let arg = a.count > 1 ? second : first, c = a.count > 1 ? first.intValue : 1
            guard sounds.indices.contains(c), c > 0 else { break }
            if case .int(0) = arg { silence(c); sounds[c].puppet = false; break }
            if let m = context.sound(arg) ?? stage.sound(arg) { sounds[c].puppet = true; play(c, m) }
            else if case .text(let s) = arg, play(c, file: s) { sounds[c].puppet = true }
            else { warn("sound “\(arg.string)” not found") }
        case "sound":
            guard case .symbol(let q) = first, sounds.indices.contains(second.intValue), second.intValue > 0 else { break }
            let c = second.intValue
            if q == "stop" { silence(c) }
            else if q.lowercased() == "playfile", a.count > 2 { if !play(c, file: a[2].string), !a[2].string.isEmpty { warn("sound file “\(a[2].string)” not found") } }
            else if q.lowercased() == "fadein" {
                // Usually it comes before the sound itself.
                let long = Double(a.count > 2 ? a[2].intValue : 15) / 60
                sounds[c].fade = (clock.now, clock.now + long); sounds[c].fadeIn = true; audio?.volume(c, 0)
            }
            else if q.lowercased() == "fadeout", isBusy(c) { sounds[c].fadeIn = false; sounds[c].fade = (clock.now, clock.now + Double(a.count > 2 ? a[2].intValue : 15) / 60) }
        case "soundbusy": return .bool(isBusy(first.intValue))
        case "updatestage": updateFades(); updateStage(); clock.sleep(0.004)   // games repeat it in waiting loops
        case "puppettransition": if !first.isTrue { break }; puppetEffect = (first.intValue, a.count > 1 ? second.intValue * 250 : 0, a.count > 2 ? a[2].intValue : 1)
        case "puppettempo": puppetTempo = first.intValue > 0 ? Double(first.intValue) : nil
        case "puppetsprite": context.channel(first.intValue)?.puppet = second.isTrue
        case "cast", "member": if let m = context.member(first) { return .member(m.num, context) }; warn("cast \(first.string) not found")
        case "random": return .int(Int.random(in: 1...max(1, first.intValue)))
        case "cursor":
            if case .list(let l) = first { cursor = context.cursorPicture(l.v).map { .picture($0) } ?? .arrow }
            else { switch first.intValue { case 200: cursor = .hidden; case 4: cursor = .busy; case 2, 3: cursor = .cross; default: cursor = .arrow } }
            onCursor?(cursor)
        case "starttimer": timerStart = ticks
        case "rollover": let (x, y) = mouse(in: context); return .bool(context.isOver(first.intValue, x, y))
        case "nothing": clock.sleep(0.001)
        case "showglobals", "showlocals": break   // they print in the message window of the editor
        case "mousedown", "mouseup", "stilldown", "mouseh", "mousev", "ticks": return globalProp(n, a)   // written mouseDown()
        case "label": return .int(context.frame(first) ?? 0)
        case "marker": return .int(context.marker(first.intValue))
        case "preload", "preloadcast", "unload", "unloadcast", "ramneeded", "put": break
        case "string": return .text(first.string)
        case "value":
            if case .text(let s) = first { return ValueReader.read(s) ?? .empty }
            return first
        case "length": return .int(first.string.count)
        case "chars":
            guard a.count > 2 else { break }
            let s = Array(first.string), f = max(1, second.intValue), t = min(s.count, a[2].intValue)
            return .text(f <= t ? String(s[(f - 1)..<t]) : "")
        case "numtochar": return .text(windowsText([UInt8(truncatingIfNeeded: first.intValue)]))
        case "chartonum": return .int(first.string.unicodeScalars.first.map { Int($0.value) } ?? 0)
        case "inside":
            if case .list(let p) = first, case .list(let r) = second, p.v.count > 1, r.v.count > 3 {
                return .bool(Rect(l: r.v[0].intValue, t: r.v[1].intValue, r: r.v[2].intValue, b: r.v[3].intValue).contains(p.v[0].intValue, p.v[1].intValue))
            }
            return .int(0)
        case "offset":
            guard !first.string.isEmpty, let r = second.string.range(of: first.string, options: .caseInsensitive) else { return .int(0) }
            return .int(second.string.distance(from: second.string.startIndex, to: r.lowerBound) + 1)
        case "openxlib", "closexlib", "openresfile", "closeresfile": break
        case "alert": warn("alert: \(first.string)")
        case "do":
            // Only the form the games use: the name of a handler.
            let s = first.string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let m = context.globalHandler(s) { lingo.execute(m, []) } else { warn("do “\(s)” not implemented") }
        case "duplicate":
            // Of a list, a copy; of a cast member, the same member in another place.
            if case .member(let n, let p) = first, let m = p.cast[n] { if a.count > 1 { p.duplicate(m, to: second.intValue) } }
            else if case .list(let l) = first { return .list(ValueList(l.v)) }
        case "getpos", "getone":
            if case .list(let l) = first { return .int((l.v.firstIndex { $0.equals(second) } ?? -1) + 1) }
            if case .prop(let p) = first { return .int((p.v.firstIndex { $0.equals(second) } ?? -1) + 1) }
        case "deleteat":
            let i = second.intValue - 1
            if case .list(let l) = first, l.v.indices.contains(i) { l.v.remove(at: i) }
            if case .prop(let p) = first, p.v.indices.contains(i) { p.v.remove(at: i); p.k.remove(at: i) }
        case "beep": onBeep?()
        case "halt", "quit": if ignoresQuit { warn("quit"); context.jump = context.frame(.text("Dispatch")) ?? 1 } else { halt() }
        case "abs": return first.isReal ? .real(abs(first.number)) : .int(abs(first.intValue))
        case "integer": return .int(Int(first.number.rounded()))
        case "rect", "point": return .list(ValueList(a))
        case "script": if let g = context.script(first) { return .script(g) }; warn("script “\(first.string)” not found")
        case "clearglobals": lingo.globals.removeAll()
        case "window":
            let k = first.string.lowercased()
            if let v = windows.first(where: { $0.name == k }) { return .window(v) }
            let v = MovieWindow(k); windows.append(v); return .window(v)
        case "open":
            if case .window(let v) = first, let p = v.movie, !v.isOpen {
                v.isOpen = true
                let previous = context; context = p; p.begin(at: 1); context = previous
            }
        case "close", "forget": if case .window(let v) = first { v.isOpen = false; present() }
        case "printfrom":
            context.draw()
            let p = context!, an = min(p.w, p.window?.rect.w ?? p.w), al = min(p.h, p.window?.rect.h ?? p.h)
            onPrint?((0..<al).flatMap { p.buffer[($0 * p.w)..<($0 * p.w + an)] }, an, al, p.colors)
        case "count":
            if case .list(let l) = first { return .int(l.v.count) }; if case .prop(let p) = first { return .int(p.v.count) }; return .int(0)
        case "getat", "getprop", "getaprop":
            if case .list(let l) = first { let i = second.intValue - 1; return l.v.indices.contains(i) ? l.v[i] : .empty }
            if case .prop(let p) = first {
                if n == "getat" { let i = second.intValue - 1; return p.v.indices.contains(i) ? p.v[i] : .empty }
                if let i = keyIndex(p, second) { return p.v[i] }
            }
        case "setat":
            guard a.count > 2 else { break }
            let i = second.intValue - 1
            if case .list(let l) = first, i >= 0, i < 100_000 { while l.v.count <= i { l.v.append(.int(0)) }; l.v[i] = a[2] }
            if case .prop(let p) = first, p.v.indices.contains(i) { p.v[i] = a[2] }
        case "add" where { if case .list(let l) = first { return l.sorted }; return false }():
            if case .list(let l) = first { l.v.insert(second, at: l.v.firstIndex { second.isLess($0) } ?? l.v.count) }
        case "add", "append": if case .list(let l) = first { l.v.append(second) }
        case "addat": if a.count > 2, case .list(let l) = first { while l.v.count < second.intValue - 1 { l.v.append(.int(0)) }; l.v.insert(a[2], at: max(0, second.intValue - 1)) }
        case "addprop": if a.count > 2, case .prop(let p) = first { p.add(second, a[2]) }
        case "deleteprop": if case .prop(let p) = first, let i = keyIndex(p, second) { p.k.remove(at: i); p.v.remove(at: i) }
        case "getpropat": if case .prop(let p) = first, p.k.indices.contains(second.intValue - 1) { return p.k[second.intValue - 1] }
        case "findpos": if case .prop(let p) = first { return .int((keyIndex(p, second) ?? -1) + 1) }
        case "sort":
            if case .list(let l) = first { l.v.sort { $0.isLess($1) }; l.sorted = true }
            if case .prop(let p) = first { p.sort() }
        case "objectp": switch first { case .object(let o) where o.props["#gone"] != nil: return .int(0); case .object, .file, .list, .prop, .window: return .int(1); default: return .int(0) }
        case "voidp": if case .empty = first { return .int(1) }; return .int(0)
        case "sqrt": return .real(first.number > 0 ? first.number.squareRoot() : 0)
        case "dontpassevent": break
        case "spritebox": if a.count > 4 { context.box(first.intValue, Rect(l: second.intValue, t: a[2].intValue, r: a[3].intValue, b: a[4].intValue)) }
        case "setprop", "setaprop":
            if a.count > 2, case .prop(let p) = first { if let i = keyIndex(p, second) { p.v[i] = a[2] } else if n == "setaprop" { p.add(second, a[2]) } }
        default: warn("function “\(n)” not implemented")
        }
        return .empty
    }
}
