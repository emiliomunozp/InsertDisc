import Foundation

final class Channel {
    var d = SpriteData()
    var puppet = false
    var visible = true
    var loopStep = 0
    var video: VideoState?
}

/// Secondary window ("Movie In A Window").
final class MovieWindow {
    let name: String
    var rect = Rect()
    var file = ""
    var movie: Movie?
    var isOpen = false
    init(_ n: String) { name = n }
}

/// A running movie, with its own cast, score, channels and buffer.
final class Movie {
    let name: String
    var source = "" { didSet { (Array(scripts.values) + factories.values).forEach { $0.source = source } } }   // the name it was asked by
    unowned let player: Player
    let file: RIFXFile
    let d4: Bool                      // made with Director 4
    private let shared: RIFXFile?     // Director 4: SHARED.DIR, a cast for every movie of the folder
    private(set) var colors = Colors.mac
    private var palettes: [Int: Colors] = [:]
    private(set) var palette = 0      // cast member of the palette in use; 0 = the system one
    let w: Int, h: Int, background: UInt8, initialTempo: Int
    private(set) var cast: [Int: CastMember] = [:]
    private var byName: [String: CastMember] = [:]
    private var soundsByName: [String: CastMember] = [:]
    private var scripts: [Int: Script] = [:]
    private var globals: [Script] = []
    private var factories: [String: Script] = [:]
    private(set) var labels: [(frame: Int, name: String)] = []
    let score: Score
    var channels: [Channel]
    var buffer: [UInt8] { didSet { revision &+= 1 } }
    private(set) var revision = 0
    var drawn = 0, drawnRevision = -1
    var current = 1
    var jump: Int?
    var clickOn = 0, clickLoc = (0, 0)
    var tempo: Double
    var nextTime = 0.0
    var waitsForSound = 0, waitsForClick = false
    var drag: (channel: Int, dx: Int, dy: Int)?
    weak var window: MovieWindow?

    init?(name: String, data: [UInt8], base: Int = 0, shared: RIFXFile? = nil, player: Player) {
        guard let a = RIFXFile(data, base: base), let sc = a.last("VWSC"), let cf = a.last("VWCF") else { return nil }
        self.name = name; self.player = player; file = a; d4 = cf.u16(36) < 0x4b1; self.shared = cf.u16(36) < 0x4b1 ? shared : nil
        h = max(1, cf.i16(8) - cf.i16(4)); w = max(1, cf.i16(10) - cf.i16(6))
        background = UInt8(cf.u16(26) & 255)
        initialTempo = max(1, cf.u16(54)); tempo = Double(initialTempo)
        score = Score(sc)
        channels = (0..<48).map { _ in Channel() }
        buffer = [UInt8](repeating: background, count: w * h)
        for f in [self.shared, a] {
            guard let f, let cas = f.last("CAS*") else { continue }
            let first = f.last("VWCF")?.u16(12) ?? 1
            for i in 0..<cas.count / 4 where cas.u32(4 * i) != 0 {
                let m = CastMember(num: i + first, resID: cas.u32(4 * i), file: f, d4: d4)
                cast[m.num] = m; m.movie = self; m.shared = f !== a
                // What a movie writes there is still there in the next one.
                if m.shared, let t = player.sharedTexts[m.num] { m.text = t }
            }
        }
        if d4 { for f in [self.shared, a] { if let f { readScripts4(f) } } }
        index()
        if !d4, let ln = a.last("Lnam") {
            let N = Script.readNames(ln)
            for i in a.all("Lscr") { let g = Script(a.chunk(i), names: N); scripts[g.member] = g }
        }
        for n in scripts.keys.sorted() where cast[n]?.kind == .script && cast[n]!.spec.u16(0) == 3 { globals.append(scripts[n]!) }
        if let l = a.last("VWLB") {
            // Table of (frame, offset) with a closing entry, followed by the text.
            let n = l.u16(0), texts = 2 + 4 * (n + 1)
            for i in 0..<n {
                let a = l.u16(4 + 4 * i), b = l.u16(8 + 4 * i)
                labels.append((l.u16(2 + 4 * i), l.text(texts + a, b - a)))
            }
        }
        if d4 { setPalette(cf.i16(70)) }
    }
    /// Director 4 numbers its scripts apart: each member says which entry of the context ("Lctx") is its own.
    private func readScripts4(_ f: RIFXFile) {
        guard let ln = f.last("Lnam"), let c = f.last("Lctx") else { return }
        let N = Script.readNames(ln), table = c.u16(16), n = c.u32(8)
        for m in cast.values where m.file === f && m.scriptID > 0 && m.scriptID <= n {
            let i = c.i32(table + 12 * (m.scriptID - 1) + 4)
            if i > 0, f.res.indices.contains(i), f.res[i].tag == "Lscr" { scripts[m.num] = Script(f.chunk(i), names: N, member: m.num) }
        }
        // Kinds of objects are entries of their own, marked as such.
        for e in 0..<n {
            let i = c.i32(table + 12 * e + 4)
            guard i > 0, f.res.indices.contains(i), f.res[i].tag == "Lscr" else { continue }
            let b = f.chunk(i)
            if b.u16(40) & 0x10 != 0 { let g = Script(b, names: N, member: b.u16(46)); if let k = g.factory { factories[k] = g } }
        }
    }
    private func index() {
        byName = [:]; soundsByName = [:]
        for n in cast.keys.sorted() {
            let m = cast[n]!, k = m.name.lowercased()
            if k.isEmpty { continue }
            if byName[k] == nil { byName[k] = m }
            if m.kind == .sound, soundsByName[k] == nil { soundsByName[k] = m }
        }
    }
    func duplicate(_ from: CastMember, to n: Int) { cast[n] = from.copy(to: n, d4: d4); index() }

    func setPalette(_ n: Int) {
        guard n != palette, n > 0, let m = cast[n], m.kind == .palette else { return }
        if palettes[n] == nil { palettes[n] = m.file.child(m.resID, "CLUT").flatMap { Colors(clut: $0) } }
        guard let p = palettes[n] else { return }
        palette = n; use(p)
    }
    /// Changes the colors without changing how the current picture looks.
    private func use(_ p: Colors) {
        if p !== colors { let t = p.translation(from: colors); for i in buffer.indices { buffer[i] = t[Int(buffer[i])] } }
        colors = p
    }
    func inherit(_ o: Movie) { buffer = o.buffer; let mine = colors; colors = o.colors; use(mine) }

    func member(_ v: Value) -> CastMember? {
        switch v {
        case .text(let s): return byName[s.lowercased()] ?? Int(s).flatMap { cast[$0] }
        case .member(let n, _): return cast[n]
        default: return cast[v.intValue]
        }
    }
    func sound(_ v: Value) -> CastMember? {
        if case .text(let s) = v { return soundsByName[s.lowercased()] }
        return cast[v.intValue].flatMap { $0.kind == .sound ? $0 : nil }
    }
    func factory(_ n: String) -> Script? { factories[n] }
    func script(_ v: Value) -> Script? { member(v).flatMap { scripts[$0.num] } }
    func script(_ n: Int) -> Script? { cast[n]?.scriptDisabled == true ? nil : scripts[n] }
    func scriptEvenIfDisabled(_ n: Int) -> Script? { scripts[n] }
    func globalHandler(_ n: String) -> Handler? {
        for g in globals { if let m = g.byName[n] { return m } }
        return nil
    }
    func frame(_ v: Value) -> Int? {
        if case .text(let s) = v {
            if let e = labels.first(where: { $0.name.lowercased() == s.lowercased() }) { return e.frame }
            return Int(s)
        }
        return v.intValue
    }
    func marker(_ n: Int) -> Int {
        let order = labels.map(\.frame).sorted()
        let i = (order.lastIndex { $0 <= current } ?? -1) + n
        return order.isEmpty ? current : order[max(0, min(order.count - 1, i))]
    }
    var frameData: Frame { score.frames.indices.contains(current - 1) ? score.frames[current - 1] : Frame() }

    // MARK: Channels

    func channel(_ n: Int) -> Channel? { n >= 1 && n <= channels.count ? channels[n - 1] : nil }

    /// Scripts may fill a channel before the score does: it takes the ink it will have there, not an opaque one.
    private func firstInk(_ i: Int) -> Int {
        if let k = firstInks[i] { return k }
        let k = score.frames.lazy.compactMap { $0.sprites.indices.contains(i) && $0.sprites[i].member != 0 ? $0.sprites[i].ink : nil }.first ?? 0
        firstInks[i] = k
        return k
    }
    private var firstInks: [Int: Int] = [:]

    func loadSprites() {
        let s = frameData.sprites
        for (i, c) in channels.enumerated() {
            let previous = c.d.member
            let new = i < s.count ? s[i] : SpriteData()
            // A sprite's script always comes from the score, even for puppets.
            if c.puppet { c.d.script = new.script } else { c.d = new }
            if c.d.member == 0 { c.d.ink = firstInk(i) }
            c.loopStep = c.d.member == previous ? c.loopStep + 1 : 0
            // A video runs by itself unless told otherwise, but not before a script has had the chance to set it up.
            if let v = c.video, v.member == c.d.member { v.frames += 1; if v.frames == 1, !v.touched, cast[v.member]?.startsPaused == false { run(v, rate: 1) } }
            syncVideo(c)
        }
    }
    // MARK: Videos

    func videoFile(_ m: CastMember) -> VideoFile? { m.kind == .video ? player.fileVideo(m.fileName ?? m.name) : nil }
    /// The video of a channel lives as long as its member stays there.
    private func syncVideo(_ c: Channel) {
        if c.video?.member == c.d.member { return }
        if let v = c.video { if v.isPlaying(player.clock.now) { player.silence(0) }; c.video = nil }
        if let m = cast[c.d.member], let f = videoFile(m) { c.video = VideoState(member: m.num, f) }
    }
    private func run(_ v: VideoState, rate: Double) {
        let now = player.clock.now, was = v.isPlaying(now)
        v.set(rate: rate, now)
        if v.isPlaying(now) { player.playVideo(v, from: v.time(now)) } else if was { player.silence(0) }
    }
    private func seek(_ v: VideoState, _ s: Double) {
        let now = player.clock.now
        v.set(time: s, now)
        if v.isPlaying(now) { player.playVideo(v, from: v.time(now)) }
    }
    func restoreVideo(_ n: Int, time: Double, rate: Double) {
        guard let c = channel(n) else { return }
        syncVideo(c)
        if let v = c.video { v.touched = true; v.frames = 1; seek(v, time); run(v, rate: rate) }
    }
    func stopVideos() { for c in channels where c.video != nil { if c.video!.isPlaying(player.clock.now) { player.silence(0) }; c.video = nil } }
    /// True if some video has a new picture to show.
    func videosMoved() -> Bool {
        var r = false
        let now = player.clock.now
        for c in channels where c.visible {
            guard let v = c.video else { continue }
            if v.rate != 0, !v.isPlaying(now), cast[v.member]?.loops == true { seek(v, 0); run(v, rate: 1) }
            if v.decoder.index(at: v.time(now)) != v.decoder.shown { r = true }
        }
        return r
    }

    func rectOf(_ d: SpriteData) -> Rect? {
        guard let m = cast[d.member] else { return nil }
        switch m.kind {
        case .bitmap, .filmLoop, .video:
            let mw = m.rect.w, mh = m.rect.h
            let sw = d.stretched ? d.w : mw, sh = d.stretched ? d.h : mh
            let rx = mw > 0 ? m.regX * sw / mw : 0, ry = mh > 0 ? m.regY * sh / mh : 0
            return Rect(l: d.x - rx, t: d.y - ry, r: d.x - rx + sw, b: d.y - ry + sh)
        case .text, .button:
            return Rect(l: d.x, t: d.y, r: d.x + m.rect.w, b: d.y + max(m.rect.h, m.spec.u16(22)))
        default: return Rect(l: d.x, t: d.y, r: d.x + d.w, b: d.y + d.h)
        }
    }
    /// Makes a sprite fill a rectangle.
    func box(_ n: Int, _ r: Rect) {
        guard let c = channel(n) else { return }
        c.d.stretched = true; c.d.w = max(0, r.w); c.d.h = max(0, r.h); c.d.x = r.l; c.d.y = r.t
        if let q = rectOf(c.d) { c.d.x += r.l - q.l; c.d.y += r.t - q.t }
    }
    func rectSprite(_ n: Int) -> Rect? { channel(n).flatMap { rectOf($0.d) } }

    func getSprite(_ n: Int, _ p: Int) -> Value {
        guard let c = channel(n) else { return .int(0) }
        let r = { self.rectOf(c.d) ?? Rect() }
        switch p {
        case 2: return .int(c.d.bg)
        case 3: return .int(r().b)
        case 4: return .int(c.d.member)
        case 7: return .int(c.d.fg)
        case 8: return .int(r().h)
        case 10: return .int(c.d.ink)
        case 33: return .list(ValueList([.int(c.d.x), .int(c.d.y)]))
        case 11: return .int(r().l)
        case 13: return .int(c.d.x)
        case 14: return .int(c.d.y)
        case 15: return .int(c.video.map { $0.isPlaying(player.clock.now) ? 1 : 0 } ?? 0)
        case 16: return .int(c.video.map { Int($0.time(player.clock.now) * 60) } ?? 0)
        case 20: return .int(0)
        case 21: return .int(c.video.map { Int($0.decoder.file.duration * 60) } ?? 0)
        case 29: return .int(c.d.script)
        case 18: return .bool(c.puppet)
        case 19: return .int(r().r)
        case 23: return .int(r().t)
        case 25: return .bool(c.visible)
        case 27: return .int(r().w)
        case 30: return .bool(c.d.moveable)
        default: player.warn("get sprite property \(p)"); return .int(0)
        }
    }
    func setSprite(_ n: Int, _ p: Int, _ v: Value) {
        guard let c = channel(n) else { return }
        switch p {
        case 2: c.d.bg = v.intValue & 255
        case 4: if v.intValue >= 0, c.d.member != v.intValue { c.d.member = v.intValue; c.loopStep = 0; syncVideo(c) }   // -1 is a name that was not found
        case 7: c.d.fg = v.intValue & 255
        case 8: c.d.h = v.intValue   // only shows in stretched sprites and shapes
        case 27: c.d.w = v.intValue
        case 10: c.d.ink = v.intValue & 63
        case 13: c.d.x = v.intValue
        case 14: c.d.y = v.intValue
        case 15: if let x = c.video { x.touched = true; run(x, rate: v.number) }
        case 16: if let x = c.video { x.touched = true; seek(x, v.number / 60) }
        case 18: c.puppet = v.isTrue
        case 25: c.visible = v.isTrue
        case 30: c.d.moveable = v.isTrue
        case 33: if case .list(let l) = v, l.v.count > 1 { c.d.x = l.v[0].intValue; c.d.y = l.v[1].intValue }
        default: player.warn("set sprite property \(p)")
        }
    }

    /// A cursor made of one or two cast members: the drawing and what it covers.
    func cursorPicture(_ l: [Value]) -> CursorPicture? {
        guard let m = l.first.flatMap({ member($0) }), let p = m.pixmap else { return nil }
        let k = l.count > 1 ? member(l[1]) : nil, q = k?.pixmap
        var o = [UInt8](repeating: 0, count: 256)
        for y in 0..<16 { for x in 0..<16 {
            let ink = x < p.w && y < p.h && p.px[y * p.w + x] != 0
            // The mask goes from the same corner as the drawing.
            let covered = q.map { x < $0.w && y < $0.h && $0.px[y * $0.w + x] != 0 } ?? ink
            o[y * 16 + x] = covered ? (ink ? 2 : 1) : ink ? 2 : 0
        } }
        return CursorPicture(points: o, x: max(0, min(15, m.regX)), y: max(0, min(15, m.regY)))
    }

    // MARK: Mouse and messages

    private func isHit(_ c: Channel, _ x: Int, _ y: Int) -> Bool {
        guard c.visible, c.d.member != 0, let r = rectOf(c.d), r.contains(x, y) else { return false }
        if c.d.ink == 8, let m = cast[c.d.member]?.pixmap, r.w > 0, r.h > 0 {
            return m.matte[(y - r.t) * m.h / r.h * m.w + (x - r.l) * m.w / r.w] == 1
        }
        return true
    }
    func isOver(_ n: Int, _ x: Int, _ y: Int) -> Bool { channel(n).map { isHit($0, x, y) } ?? false }
    func activeSpriteAt(_ x: Int, _ y: Int) -> Int {
        for i in stride(from: channels.count, to: 0, by: -1) {
            let c = channels[i - 1]
            if (c.d.script != 0 || script(c.d.member) != nil || c.d.moveable) && isHit(c, x, y) { return i }
        }
        return 0
    }
    /// The cast member under the mouse, whether it reacts or not.
    func memberAt(_ x: Int, _ y: Int) -> Int { channels.last { isHit($0, x, y) }?.d.member ?? -1 }
    func send(_ n: String, sprite: Int = 0) {
        var chain: [Script?] = []
        if let c = channel(sprite) { chain += [script(c.d.script), script(c.d.member)] }
        chain.append(script(frameData.script))
        let previous = player.context; player.context = self; defer { player.context = previous }
        for g in chain { if let m = g?.byName[n] { player.lingo.execute(m, []); return } }
        if let m = globalHandler(n) { player.lingo.execute(m, []) }
    }
    /// Director repeats it while nothing else happens; once per tick is plenty.
    private func idle() {
        guard lastIdle != player.ticks, let m = globalHandler("idle") else { return }
        lastIdle = player.ticks
        let previous = player.context; player.context = self; defer { player.context = previous }
        player.lingo.execute(m, [])
    }
    private var lastIdle = -1
    private(set) var inFrameScript = false
    /// Last folder of the path it was asked by.
    var folder = ""
    func moveDragged() {
        guard let a = drag, let c = channel(a.channel) else { return }
        let (x, y) = player.mouse(in: self)
        c.d.x = x - a.dx; c.d.y = y - a.dy
    }

    // MARK: Playback

    func begin(at n: Int) {
        current = max(1, min(n, max(1, score.frames.count)))
        loadSprites()
        send("startmovie")
        enter(jump ?? current)
    }
    func enter(_ n: Int) {
        jump = nil
        current = max(1, min(n, max(1, score.frames.count)))
        loadSprites()
        let c = frameData
        waitsForSound = 0; waitsForClick = false
        var delay: Double?
        switch c.tempo {
        case 0: break
        case 1...120: tempo = Double(c.tempo); player.puppetTempo = nil
        case 128: waitsForClick = true
        case 135: waitsForSound = 1
        case 134: waitsForSound = 2
        case 162...: delay = Double(256 - c.tempo)
        default: break
        }
        if window == nil {
            if c.palette > 0 { setPalette(c.palette) }
            player.scoreSound(1, c.sound1, self); player.scoreSound(2, c.sound2, self)
            if c.transition != 0, let t = cast[c.transition], t.kind == .transition {
                let old = buffer
                draw()
                player.transition(from: old, in: self, ms: t.spec.u16(4), block: max(1, t.spec.u8(1)))
            }
            if c.effect != 0 {
                let old = buffer
                draw()
                player.transition(from: old, in: self, ms: c.effectTime, block: c.effectBlock, kind: c.effect)
            }
        }
        send("enterframe")
        draw(); player.present()
        nextTime = player.clock.now + (delay ?? 1 / (player.puppetTempo ?? tempo))
    }
    /// Advances if it is time to; returns false if it still has to wait.
    func advance() -> Bool {
        if let s = jump { enter(s); return true }
        if player.clock.now < nextTime { idle(); return false }
        if waitsForClick { return false }
        if waitsForSound != 0 && player.isBusy(waitsForSound) { return false }
        idle()
        inFrameScript = true; send("exitframe"); inFrameScript = false
        if player.pendingMovie != nil || player.stopped { return true }
        if let s = jump { enter(s) } else if current < score.frames.count { enter(current + 1) }
        else { nextTime = player.clock.now + 1 / tempo }
        return true
    }
}
