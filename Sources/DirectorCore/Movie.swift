import Foundation

final class Channel {
    var d = SpriteData()
    var puppet = false
    var visible = true
    var loopStep = 0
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
    unowned let player: Player
    let file: RIFXFile
    let w: Int, h: Int, background: UInt8, initialTempo: Int
    private(set) var cast: [Int: CastMember] = [:]
    private var byName: [String: CastMember] = [:]
    private var soundsByName: [String: CastMember] = [:]
    private var scripts: [Int: Script] = [:]
    private var globals: [Script] = []
    private(set) var labels: [(frame: Int, name: String)] = []
    let score: Score
    var channels: [Channel]
    var buffer: [UInt8]
    var current = 1
    var jump: Int?
    var clickOn = 0
    var tempo: Double
    var nextTime = 0.0
    var waitsForSound = 0, waitsForClick = false
    var drag: (channel: Int, dx: Int, dy: Int)?
    weak var window: MovieWindow?

    init?(name: String, data: [UInt8], base: Int = 0, player: Player) {
        guard let a = RIFXFile(data, base: base), let sc = a.last("VWSC"), let cf = a.last("VWCF") else { return nil }
        self.name = name; self.player = player; file = a
        h = max(1, cf.i16(8) - cf.i16(4)); w = max(1, cf.i16(10) - cf.i16(6))
        background = UInt8(cf.u16(26) & 255)
        initialTempo = max(1, cf.u16(54)); tempo = Double(initialTempo)
        score = Score(sc)
        channels = (0..<48).map { _ in Channel() }
        buffer = [UInt8](repeating: background, count: w * h)
        let first = cf.u16(12)
        if let cas = a.last("CAS*") {
            for i in 0..<cas.count / 4 where cas.u32(4 * i) != 0 {
                let m = CastMember(num: i + first, resID: cas.u32(4 * i), file: a)
                cast[m.num] = m
            }
        }
        for n in cast.keys.sorted() {
            let m = cast[n]!, k = m.name.lowercased()
            if k.isEmpty { continue }
            if byName[k] == nil { byName[k] = m }
            if m.kind == .sound, soundsByName[k] == nil { soundsByName[k] = m }
        }
        if let ln = a.last("Lnam") {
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
    }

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
    func script(_ v: Value) -> Script? { member(v).flatMap { scripts[$0.num] } }
    func script(_ n: Int) -> Script? { cast[n]?.scriptDisabled == true ? nil : scripts[n] }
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

    func loadSprites() {
        let s = frameData.sprites
        for (i, c) in channels.enumerated() {
            let previous = c.d.member
            let new = i < s.count ? s[i] : SpriteData()
            // A sprite's script always comes from the score, even for puppets.
            if c.puppet { c.d.script = new.script } else { c.d = new }
            c.loopStep = c.d.member == previous ? c.loopStep + 1 : 0
        }
    }
    func rectOf(_ d: SpriteData) -> Rect? {
        guard let m = cast[d.member] else { return nil }
        switch m.kind {
        case .bitmap, .filmLoop:
            let mw = m.rect.w, mh = m.rect.h
            let sw = d.stretched ? d.w : mw, sh = d.stretched ? d.h : mh
            let rx = mw > 0 ? m.regX * sw / mw : 0, ry = mh > 0 ? m.regY * sh / mh : 0
            return Rect(l: d.x - rx, t: d.y - ry, r: d.x - rx + sw, b: d.y - ry + sh)
        case .text, .button:
            return Rect(l: d.x, t: d.y, r: d.x + m.rect.w, b: d.y + max(m.rect.h, m.spec.u16(22)))
        default: return Rect(l: d.x, t: d.y, r: d.x + d.w, b: d.y + d.h)
        }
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
        case 11: return .int(r().l)
        case 13: return .int(c.d.x)
        case 14: return .int(c.d.y)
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
        case 4: if c.d.member != v.intValue { c.d.member = v.intValue; c.loopStep = 0 }
        case 7: c.d.fg = v.intValue & 255
        case 10: c.d.ink = v.intValue & 63
        case 13: c.d.x = v.intValue
        case 14: c.d.y = v.intValue
        case 18: c.puppet = v.isTrue
        case 25: c.visible = v.isTrue
        case 30: c.d.moveable = v.isTrue
        default: player.warn("set sprite property \(p)")
        }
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
    func send(_ n: String, sprite: Int = 0) {
        var chain: [Script?] = []
        if let c = channel(sprite) { chain += [script(c.d.script), script(c.d.member)] }
        chain.append(script(frameData.script))
        let previous = player.context; player.context = self; defer { player.context = previous }
        for g in chain { if let m = g?.byName[n] { player.lingo.execute(m, []); return } }
        if let m = globalHandler(n) { player.lingo.execute(m, []) }
    }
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
            player.scoreSound(1, c.sound1, self); player.scoreSound(2, c.sound2, self)
            if c.transition != 0, let t = cast[c.transition], t.kind == .transition {
                let old = buffer
                draw()
                player.transition(from: old, in: self, ms: t.spec.u16(4), block: max(1, t.spec.u8(1)))
            }
        }
        draw(); player.present()
        nextTime = player.clock.now + (delay ?? 1 / (player.puppetTempo ?? tempo))
    }
    /// Advances if it is time to; returns false if it still has to wait.
    func advance() -> Bool {
        if let s = jump { enter(s); return true }
        if player.clock.now < nextTime { return false }
        if waitsForClick { return false }
        if waitsForSound != 0 && player.isBusy(waitsForSound) { return false }
        send("exitframe")
        if player.pendingMovie != nil || player.stopped { return true }
        if let s = jump { enter(s) } else if current < score.frames.count { enter(current + 1) }
        else { nextTime = player.clock.now + 1 / tempo }
        return true
    }
}
