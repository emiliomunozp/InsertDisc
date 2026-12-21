import Foundation

/// Saved games. Between two steps of the player no Lingo code is running, so the whole state is plain data:
/// movies, sprites, globals and the objects they point to, and the sounds being played.
private struct SavedValue: Codable {
    var t: String, i: Int?, d: Double?, s: String?, l: [SavedValue]?
    init(t: String, i: Int? = nil, d: Double? = nil, s: String? = nil, l: [SavedValue]? = nil) { self.t = t; self.i = i; self.d = d; self.s = s; self.l = l }
}
private struct SavedObject: Codable { var script: Int, names: [String], values: [SavedValue] }
private struct SavedScript: Codable { var movie: String, member: Int, factory: String? }
private struct SavedPairs: Codable { var k: [SavedValue], v: [SavedValue] }
private struct SavedMember: Codable { var num: Int, text: String, color: Int?, off: Bool, from: Int?, rx: Int?, ry: Int?, align: Int? }
private struct SavedVideo: Codable { var time: Double, rate: Double }
private struct SavedChannel: Codable { var d: SpriteData, puppet: Bool, visible: Bool, step: Int, video: SavedVideo? }
private struct SavedMovie: Codable {
    var source: String, window: Int?, current: Int, jump: Int?, clickOn: Int, tempo: Double, wait: Double, forSound: Int, forClick: Bool
    var channels: [SavedChannel], members: [SavedMember], buffer: Data, palette: Int?
}
private struct SavedWindow: Codable { var name: String, rect: Rect, file: String, open: Bool, movie: Int? }
private struct SavedSound: Codable { var busy: Bool, puppet: Bool, last: Int, movie: String?, member: Int?, file: String?, level: Int? }
private struct SavedPlay: Codable { var movie: String, frame: Int }
private struct SavedGame: Codable {
    var version = 1
    var movies: [SavedMovie], windows: [SavedWindow], scripts: [SavedScript], lists: [[SavedValue]], pairs: [SavedPairs], objects: [SavedObject]
    var globals: [String: SavedValue], sounds: [SavedSound], puppetTempo: Double?, timer: Int, key: String, cursor: Int, plays: [SavedPlay]?, delimiter: String?, drawnCursor: CursorPicture?, sortedLists: [Int]?, sortedPairs: [Int]?, sharedTexts: [Int: String]?, resume: String?
}

extension Player {
    /// nil while something cannot be interrupted: the caller tries again on the next step.
    func capture() -> Data? {
        guard let stage, pendingMovie == nil else { return nil }
        let all = [stage] + windows.compactMap { $0.movie }
        if all.contains(where: { $0.drag != nil }) { return nil }
        var movies = all, scripts: [Script] = [], lists: [ValueList] = [], pairs: [PropertyList] = [], objects: [ScriptObject] = []
        func index<T: AnyObject>(_ x: T, _ a: inout [T]) -> Int { if let i = a.firstIndex(where: { $0 === x }) { return i }; a.append(x); return a.count - 1 }
        func windowIndex(_ w: MovieWindow) -> Int { if let i = windows.firstIndex(where: { $0 === w }) { return i }; windows.append(w); return windows.count - 1 }
        func pack(_ v: Value) -> SavedValue {
            switch v {
            case .empty: return SavedValue(t: "e")
            case .int(let i): return SavedValue(t: "i", i: i)
            case .real(let d): return SavedValue(t: "d", d: d)
            case .text(let s): return SavedValue(t: "t", s: s)
            case .symbol(let s): return SavedValue(t: "y", s: s)
            case .list(let l): return SavedValue(t: "l", i: index(l, &lists))
            case .prop(let p): return SavedValue(t: "p", i: index(p, &pairs))
            case .object(let o): return SavedValue(t: "o", i: index(o, &objects))
            case .script(let s): return SavedValue(t: "s", i: index(s, &scripts))
            case .member(let n, let m): return SavedValue(t: "m", i: n, d: Double(index(m, &movies)))
            case .window(let w): return SavedValue(t: "w", i: windowIndex(w))
            case .file: return SavedValue(t: "e")   // only used while starting
            case .stage: return SavedValue(t: "g")
            case .args(let l, let r): return SavedValue(t: "a", i: r ? 1 : 0, l: l.map(pack))
            }
        }
        let globals = lingo.globals.mapValues(pack)
        // Packing a list or an object can discover more of them.
        var pl: [[SavedValue]] = [], pp: [SavedPairs] = [], po: [SavedObject] = []
        while pl.count < lists.count || pp.count < pairs.count || po.count < objects.count {
            if pl.count < lists.count { let l = lists[pl.count]; pl.append(l.v.map(pack)) }
            if pp.count < pairs.count { let p = pairs[pp.count]; pp.append(SavedPairs(k: p.k.map(pack), v: p.v.map(pack))) }
            if po.count < objects.count { let o = objects[po.count], n = o.props.keys.sorted(); po.append(SavedObject(script: index(o.script, &scripts), names: n, values: n.map { pack(o.props[$0]!) })) }
        }
        let now = clock.now
        let pm = movies.map { m in
            SavedMovie(source: m.source, window: m.window.flatMap { w in windows.firstIndex { $0 === w } }, current: m.current, jump: m.jump, clickOn: m.clickOn, tempo: m.tempo, wait: max(0, m.nextTime - now),
                       forSound: m.waitsForSound, forClick: m.waitsForClick, channels: m.channels.map { SavedChannel(d: $0.d, puppet: $0.puppet, visible: $0.visible, step: $0.loopStep, video: $0.video.map { SavedVideo(time: $0.time(now), rate: $0.isPlaying(now) ? $0.rate : 0) }) },
                       members: m.cast.values.filter { $0.version > 0 || $0.scriptDisabled || $0.origin != nil || $0.moved }.map { SavedMember(num: $0.num, text: $0.text, color: $0.textColor, off: $0.scriptDisabled, from: $0.origin, rx: $0.moved ? $0.regX : nil, ry: $0.moved ? $0.regY : nil, align: $0.alignment) }, buffer: Data(m.buffer), palette: m.palette)
        }
        let s = SavedGame(movies: pm, windows: windows.map { w in SavedWindow(name: w.name, rect: w.rect, file: w.file, open: w.isOpen, movie: w.movie.flatMap { m in movies.firstIndex { $0 === m } }) },
                          scripts: scripts.map { SavedScript(movie: $0.source, member: $0.member, factory: $0.factory) }, lists: pl, pairs: pp, objects: po, globals: globals,
                          sounds: sounds.map { SavedSound(busy: $0.end > now, puppet: $0.puppet, last: $0.last, movie: $0.source, member: $0.member, file: $0.file, level: $0.level) },
                          puppetTempo: puppetTempo, timer: ticks - timerStart, key: key, cursor: cursor == .hidden ? 1 : cursor == .busy ? 2 : cursor == .cross ? 3 : 0,
                          plays: plays.map { SavedPlay(movie: $0.movie, frame: $0.frame) }, delimiter: String(lingo.delimiter), drawnCursor: { if case .picture(let p) = cursor { return p }; return nil }(),
                          sortedLists: lists.indices.filter { lists[$0].sorted }, sortedPairs: pairs.indices.filter { pairs[$0].sorted }, sharedTexts: sharedTexts, resume: resumePoint)
        let e = PropertyListEncoder(); e.outputFormat = .binary
        return try? e.encode(s)
    }

    /// Everything is rebuilt first: if a file is missing the running game is left as it was.
    func restore(_ d: Data) -> Bool {
        guard let s = try? PropertyListDecoder().decode(SavedGame.self, from: d), s.version == 1, !s.movies.isEmpty else { return false }
        var movies: [Movie] = []
        let texts = sharedTexts
        sharedTexts = s.sharedTexts ?? [:]
        for m in s.movies { guard let p = read(m.source) else { sharedTexts = texts; return false }; movies.append(p) }
        let windows = s.windows.map { w -> MovieWindow in let v = MovieWindow(w.name); v.rect = w.rect; v.file = w.file; v.isOpen = w.open; v.movie = w.movie.flatMap { movies.indices.contains($0) ? movies[$0] : nil }; return v }
        var extra: [String: Movie] = [:], scripts: [Script] = []
        for x in s.scripts {
            guard let p = movies.first(where: { $0.source == x.movie }) ?? extra[x.movie] ?? read(x.movie), let g = x.factory.map({ p.factory($0) }) ?? p.scriptEvenIfDisabled(x.member) else { return false }
            extra[x.movie] = p; scripts.append(g)
        }
        guard s.objects.allSatisfy({ scripts.indices.contains($0.script) }) else { return false }
        let lists = s.lists.map { _ in ValueList([]) }, pairs = s.pairs.map { _ in PropertyList() }, objects = s.objects.map { ScriptObject(scripts[$0.script]) }
        func unpack(_ v: SavedValue) -> Value {
            let i = v.i ?? 0
            switch v.t {
            case "i": return .int(i)
            case "d": return .real(v.d ?? 0)
            case "t": return .text(v.s ?? "")
            case "y": return .symbol(v.s ?? "")
            case "l" where lists.indices.contains(i): return .list(lists[i])
            case "p" where pairs.indices.contains(i): return .prop(pairs[i])
            case "o" where objects.indices.contains(i): return .object(objects[i])
            case "s" where scripts.indices.contains(i): return .script(scripts[i])
            case "m" where movies.indices.contains(Int(v.d ?? -1)): return .member(i, movies[Int(v.d!)])
            case "w" where windows.indices.contains(i): return .window(windows[i])
            case "g": return .stage
            case "a": return .args((v.l ?? []).map(unpack), i == 1)
            default: return .empty
            }
        }
        for (l, v) in zip(lists, s.lists) { l.v = v.map(unpack) }
        for (p, v) in zip(pairs, s.pairs) { p.k = v.k.map(unpack); p.v = v.v.map(unpack) }
        for i in s.sortedLists ?? [] where lists.indices.contains(i) { lists[i].sorted = true }
        for i in s.sortedPairs ?? [] where pairs.indices.contains(i) { pairs[i].sorted = true }
        for (o, v) in zip(objects, s.objects) { o.props = Dictionary(zip(v.names, v.values.map(unpack)), uniquingKeysWith: { a, _ in a }) }
        let now = clock.now
        for (m, v) in zip(movies, s.movies) {
            m.window = v.window.flatMap { windows.indices.contains($0) ? windows[$0] : nil }
            m.current = v.current; m.jump = v.jump; m.clickOn = v.clickOn; m.tempo = v.tempo; m.nextTime = now + v.wait; m.waitsForSound = v.forSound; m.waitsForClick = v.forClick
            for (c, x) in zip(m.channels, v.channels) { c.d = x.d; c.puppet = x.puppet; c.visible = x.visible; c.loopStep = x.step }
            if let n = v.palette { m.setPalette(n) }
            for x in v.members { if let o = x.from, let c = m.cast[o] { m.duplicate(c, to: x.num) } }
            for x in v.members { if let c = m.cast[x.num], let a = x.rx, let b = x.ry { c.regX = a; c.regY = b; c.moved = true } }
            for x in v.members { if let c = m.cast[x.num] { c.text = x.text; c.textColor = x.color; c.scriptDisabled = x.off; if let a = x.align { c.alignment = a } } }
            if v.buffer.count == m.buffer.count { m.buffer = [UInt8](v.buffer) }
        }
        replace(stage: movies[0], windows: windows)
        resuming = s.resume
        for (m, v) in zip(movies, s.movies) { for (i, x) in v.channels.enumerated() { if let q = x.video { m.restoreVideo(i + 1, time: q.time, rate: q.rate) } } }
        lingo.globals = s.globals.mapValues(unpack)
        plays = (s.plays ?? []).map { ($0.movie, $0.frame) }; lingo.delimiter = s.delimiter?.first ?? ","
        puppetTempo = s.puppetTempo; timerStart = ticks - s.timer; key = s.key
        for c in 1..<sounds.count {
            silence(c); sounds[c].level = 255
            guard s.sounds.indices.contains(c) else { continue }
            let v = s.sounds[c]
            sounds[c].level = v.level ?? 255; sounds[c].fadeIn = false
            // A sound that was playing starts again from its beginning.
            if v.busy, let n = v.movie, let p = movies.first(where: { $0.source == n }) ?? read(n), let m = p.cast[v.member ?? 0] { play(c, m) }
            else if v.busy, let f = v.file { play(c, file: f) }
            sounds[c].puppet = v.puppet; sounds[c].last = v.last
        }
        cursor = s.drawnCursor.map { .picture($0) } ?? [.arrow, .hidden, .busy, .cross][max(0, min(3, s.cursor))]; onCursor?(cursor)
        present()
        return true
    }

    /// Thread-safe: done between two steps. The answer arrives on the engine thread.
    public func save(_ done: @escaping (Data?) -> Void) { ask { [unowned self] in guard let d = capture() else { return false }; done(d); return true } }
    public func load(saved d: Data, _ done: @escaping (Bool) -> Void) {
        // A file that is not a saved game must not disturb what is being played.
        guard (try? PropertyListDecoder().decode(SavedGame.self, from: d)) != nil else { done(false); return }
        ask(interrupting: true) { [unowned self] in done(restore(d)); return true }
    }
}
