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
    public func sleep(_ s: Double) { now += max(s, 0) }
}

public protocol AudioOutput: AnyObject {
    func play(_ channel: Int, _ s: Sound)
    func stop(_ channel: Int)
    func volume(_ channel: Int, _ v: Float)
}

public enum Event { case down(Int, Int), up(Int, Int), key(String) }
public enum Cursor { case arrow, hidden, busy }

public final class Player {
    // Connections to the outside
    public var onPresent: (([UInt8], Int, Int) -> Void)?
    public var onPrint: (([UInt8], Int, Int) -> Void)?
    public var onCursor: ((Cursor) -> Void)?
    public var onBeep: (() -> Void)?
    /// The game tried to go to a movie that is not there. Called once per movie.
    public var onMissing: ((String) -> Void)?
    private var missing = Set<String>()
    public var onWarning: ((String) -> Void)?
    public weak var audio: AudioOutput?
    public let clock: Clock

    private let files: [String: [URL]]
    private var game: Game?
    private let lock = NSLock()
    private var queue: [Event] = []
    private var live = (x: 0, y: 0, button: false, shift: false, option: false)
    private var _stopped = false
    public private(set) var warnings: [String: Int] = [:]

    private(set) var stage: Movie!
    var context: Movie!
    var windows: [MovieWindow] = []
    lazy var lingo = Interpreter(self)
    var pendingMovie: (Value, String)?
    var puppetTempo: Double?
    var timerStart = 0
    private var key = ""
    private var mouseIsDown = false
    private var pressOrigin: Movie?
    private struct SoundState { var end = -1.0, puppet = false, last = 0, fade: (Double, Double)? }
    private var sounds = [SoundState](repeating: SoundState(), count: 9)
    var textCache: [String: (CastMember, Pixmap8)] = [:]

    public init(folder: URL, clock: Clock) {
        self.clock = clock
        var f: [String: [URL]] = [:], seen = 0
        if let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for case let u as URL in e {
                seen += 1
                if seen > 100_000 { break }   // the game is loose in a huge folder
                let x = u.pathExtension.uppercased()
                if x == "DXR" || x == "DIR" { f[u.deletingPathExtension().lastPathComponent.uppercased(), default: []].append(u) }
            }
        }
        files = f
    }
    /// Prepares a game chosen by the user; `launch` starts its first movie.
    public convenience init(game: Game, clock: Clock) { self.init(folder: game.folder, clock: clock); self.game = game }
    @discardableResult
    public func launch() -> Bool { game.map { load($0.name) } ?? false }

    // MARK: Public API (thread-safe)

    public var stopped: Bool { lock.lock(); defer { lock.unlock() }; return _stopped }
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

    func warn(_ s: String) {
        warnings[s, default: 0] += 1
        if warnings[s] == 1 { onWarning?("[\(context?.name ?? "") c\(context?.current ?? 0)] \(s)") }
    }

    // MARK: Main loop

    @discardableResult
    public func load(_ name: String, at frame: String = "1") -> Bool { openOnStage(.text(frame), name) }

    private func read(_ name: String) -> Movie? {
        if let g = game, name == g.name, let p = Movie(name: g.name, data: g.data, base: g.base, player: self) { return p }
        // Paths may be Windows or Mac style; the extension is optional.
        let path = name.uppercased().split(whereSeparator: { "\\:/".contains($0) }).map(String.init)
        var n = path.last ?? ""
        for x in [".DXR", ".DIR"] where n.hasSuffix(x) { n = String(n.dropLast(4)) }
        // If a name is repeated, the one sharing most folders with the requested path wins.
        func sharedFolders(_ u: URL) -> Int { zip(u.deletingLastPathComponent().pathComponents.reversed(), path.dropLast().reversed()).prefix { $0.uppercased() == $1 }.count }
        guard let u = files[n]?.max(by: { sharedFolders($0) < sharedFolders($1) }), let d = try? Data(contentsOf: u),
              let p = Movie(name: u.lastPathComponent.uppercased(), data: [UInt8](d), player: self) else {
            warn("cannot open movie “\(name)”"); return nil
        }
        return p
    }
    private func openOnStage(_ position: Value, _ name: String) -> Bool {
        if let e = stage { context = e; e.send("stopmovie") }
        pendingMovie = nil
        guard let p = read(name) else { return false }
        for v in windows { v.isOpen = false; v.movie = nil }
        for c in 1...2 { sounds[c].puppet = false; sounds[c].last = 0; if sounds[c].end == .infinity { silence(c) } }
        textCache.removeAll()
        // Keep the previous image in case the first frame has a transition.
        if let e = stage, e.w == p.w, e.h == p.h { p.buffer = e.buffer }
        stage = p; context = p; pressOrigin = nil
        p.begin(at: p.frame(position) ?? 1)
        return true
    }

    /// Runs one step of the loop. The engine thread calls it continuously.
    public func step() {
        guard stage != nil else { return }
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
            if stage.drag != nil { updateStage() }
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
    private func handle(_ e: Event) {
        switch e {
        case .down(let x, let y):
            mouseIsDown = true
            let (p, a, b) = movieAt(x, y)
            pressOrigin = p
            if p.waitsForClick { p.waitsForClick = false; p.nextTime = 0 }
            let s = p.activeSpriteAt(a, b)
            p.clickOn = s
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

    func present() {
        guard let f = onPresent else { return }
        var b = stage.buffer
        for v in windows where v.isOpen {
            guard let p = v.movie, let z = v.rect.intersection(Rect(l: 0, t: 0, r: stage.w, b: stage.h)) else { continue }
            for y in z.t..<z.b where y - v.rect.t < p.h {
                for x in z.l..<z.r where x - v.rect.l < p.w { b[y * stage.w + x] = p.buffer[(y - v.rect.t) * p.w + x - v.rect.l] }
            }
        }
        f(b, stage.w, stage.h)
    }
    func updateStage() { context.draw(); if context !== stage { stage.draw() }; present() }

    func transition(from old: [UInt8], in p: Movie, ms: Int, block: Int) {
        let dur = ms == 0 ? 0.25 : Double(ms) / 1000, new = p.buffer, t = max(block, 1)
        let cols = (p.w + t - 1) / t, rows = (p.h + t - 1) / t
        let order = Array(0..<cols * rows).shuffled(), start = clock.now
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
    private func silence(_ c: Int) {
        guard sounds.indices.contains(c) else { return }
        sounds[c].end = -1; sounds[c].fade = nil; audio?.stop(c)
    }
    private func play(_ c: Int, _ m: CastMember) {
        guard let s = m.sound else { warn("sound \(m.num) unreadable"); return }
        sounds[c].end = s.loop ? .infinity : clock.now + s.duration
        sounds[c].fade = nil
        audio?.volume(c, 1); audio?.play(c, s)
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
            if q >= 1 { silence(c) } else { audio?.volume(c, Float(1 - q)) }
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
        case "frame": return .int(context.current)
        case "ticks": return .int(ticks)
        case "timer": return .int(ticks - timerStart)
        case "shiftdown": return .bool(snapshot.shift)
        case "optiondown": return .bool(snapshot.option)
        case "mousev": return .int(mouse(in: context).1)
        case "mouseh": return .int(mouse(in: context).0)
        case "mousedown": return .bool(mouseIsDown && snapshot.button)
        case "mouseup": return .bool(!(mouseIsDown && snapshot.button))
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
            switch n { case "text": return .text(m.text); case "name": return .text(m.name); case "number": return .int(i); default: break }
        case .object(let x): return x.props[n] ?? .empty
        default: break
        }
        warn("get .\(n) not implemented"); return .empty
    }
    func setProp(_ o: Value, _ n: String, _ v: Value) {
        switch (o, n) {
        case (.member(let i, let p), "text"): p.cast[i]?.text = v.string
        case (.member(let i, let p), "scripttext"): p.cast[i]?.scriptDisabled = true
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
        case "puppetsound":
            let arg = a.count > 1 ? second : first, c = a.count > 1 ? first.intValue : 1
            guard sounds.indices.contains(c), c > 0 else { break }
            if case .int(0) = arg { silence(c); sounds[c].puppet = false; break }
            if let m = context.sound(arg) ?? stage.sound(arg) { sounds[c].puppet = true; play(c, m) }
            else { warn("sound “\(arg.string)” not found") }
        case "sound":
            guard case .symbol(let q) = first, sounds.indices.contains(second.intValue), second.intValue > 0 else { break }
            let c = second.intValue
            if q == "stop" { silence(c) }
            else if q == "fadeout", isBusy(c) { sounds[c].fade = (clock.now, clock.now + Double(a.count > 2 ? a[2].intValue : 15) / 60) }
        case "soundbusy": return .bool(isBusy(first.intValue))
        case "updatestage": updateFades(); updateStage()
        case "puppettempo": puppetTempo = first.intValue > 0 ? Double(first.intValue) : nil
        case "puppetsprite": context.channel(first.intValue)?.puppet = second.isTrue
        case "cast", "member": if let m = context.member(first) { return .member(m.num, context) }; warn("cast \(first.string) not found")
        case "random": return .int(Int.random(in: 1...max(1, first.intValue)))
        case "cursor":
            switch first.intValue { case 200: onCursor?(.hidden); case 4: onCursor?(.busy); default: onCursor?(.arrow) }
        case "starttimer": timerStart = ticks
        case "rollover": let (x, y) = mouse(in: context); return .bool(context.isOver(first.intValue, x, y))
        case "nothing": clock.sleep(0.001)
        case "label": return .int(context.frame(first) ?? 0)
        case "marker": return .int(context.marker(first.intValue))
        case "preload", "ramneeded", "put": break
        case "beep": onBeep?()
        case "halt", "quit": halt()
        case "abs": return first.isReal ? .real(abs(first.number)) : .int(abs(first.intValue))
        case "integer": return .int(Int(first.number.rounded()))
        case "rect": return .list(ValueList(a))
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
            onPrint?((0..<al).flatMap { p.buffer[($0 * p.w)..<($0 * p.w + an)] }, an, al)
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
        case "add", "append": if case .list(let l) = first { l.v.append(second) }
        case "addprop": if a.count > 2, case .prop(let p) = first { p.k.append(second); p.v.append(a[2]) }
        case "setprop", "setaprop":
            if a.count > 2, case .prop(let p) = first { if let i = keyIndex(p, second) { p.v[i] = a[2] } else if n == "setaprop" { p.k.append(second); p.v.append(a[2]) } }
        default: warn("function “\(n)” not implemented")
        }
        return .empty
    }
}
