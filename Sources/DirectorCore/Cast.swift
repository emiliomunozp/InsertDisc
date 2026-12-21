import Foundation

final class Pixmap8 {
    let w: Int, h: Int
    var px: [UInt8]
    let oneBit: Bool
    init(w: Int, h: Int, px: [UInt8], oneBit: Bool) { self.w = w; self.h = h; self.px = px; self.oneBit = oneBit }
    /// 1 = opaque; white connected to the edge is transparent (Matte ink).
    lazy var matte: [UInt8] = {
        var m = [UInt8](repeating: 1, count: w * h)
        var stack: [Int] = []
        func ver(_ i: Int) { if m[i] == 1 && px[i] == 0 { m[i] = 0; stack.append(i) } }
        guard w > 0, h > 0 else { return m }
        for x in 0..<w { ver(x); ver((h - 1) * w + x) }
        for y in 0..<h { ver(y * w); ver(y * w + w - 1) }
        while let i = stack.popLast() {
            let x = i % w
            if x > 0 { ver(i - 1) }
            if x < w - 1 { ver(i + 1) }
            if i >= w { ver(i - w) }
            if i < w * (h - 1) { ver(i + w) }
        }
        return m
    }()
}

public final class Sound {
    public let name: String
    public let samples: [Float]
    public let hz: Double
    public let loop: Bool
    public var duration: Double { Double(samples.count) / hz }
    init(name: String, samples: [Float], hz: Double, loop: Bool) {
        self.name = name; self.samples = samples; self.hz = hz; self.loop = loop
    }
}

struct Rect: Equatable, Codable {
    var l = 0, t = 0, r = 0, b = 0
    var w: Int { r - l }
    var h: Int { b - t }
    func contains(_ x: Int, _ y: Int) -> Bool { x >= l && x < r && y >= t && y < b }
    func intersection(_ o: Rect) -> Rect? {
        let q = Rect(l: max(l, o.l), t: max(t, o.t), r: min(r, o.r), b: min(b, o.b))
        return q.w > 0 && q.h > 0 ? q : nil
    }
    func inside(_ o: Rect) -> Bool { l >= o.l && t >= o.t && r <= o.r && b <= o.b }
    func moved(_ x: Int, _ y: Int) -> Rect { Rect(l: l + x, t: t + y, r: r + x, b: b + y) }
}

extension Sound {
    /// Loose AIFF or WAV file, without compression.
    convenience init?(file d: [UInt8], name: String) {
        let b = Bytes(d), le = b.tag(0) == "RIFF"
        guard le && b.tag(8) == "WAVE" || b.tag(0) == "FORM" && b.tag(8).hasPrefix("AIF") else { return nil }
        func u16(_ o: Int) -> Int { le ? b.u8(o) | b.u8(o + 1) << 8 : b.u16(o) }
        func u32(_ o: Int) -> Int { le ? u16(o) | u16(o + 2) << 16 : b.u32(o) }
        var p = 12, channels = 1, bits = 8, hz = 0.0, from = 0, length = 0
        while p + 8 <= d.count {
            let n = u32(p + 4), q = p + 8
            switch b.tag(p) {
            case "COMM":
                channels = b.u16(q); bits = b.u16(q + 6)
                // 80-bit floating point number.
                hz = Double(b.u32(q + 10)) * pow(2, Double((b.u16(q + 8) & 0x7fff) - 16383 - 31))
            case "fmt ":
                guard u16(q) == 1 else { return nil }
                channels = u16(q + 2); hz = Double(u32(q + 4)); bits = u16(q + 14)
            case "SSND": from = q + 8 + b.u32(q); length = n - 8
            case "data": from = q; length = n
            default: break
            }
            p = q + n + n % 2
        }
        let size = max(1, channels) * bits / 8, n = min(length, d.count - from) / max(1, size)
        guard bits == 8 || bits == 16, hz >= 1000, from > 0, n > 0 else { return nil }
        let m: [Float] = (0..<n).map { i in
            let o = from + i * size
            if bits == 16 { return Float(Int16(truncatingIfNeeded: u16(o))) / 32768 }
            return le ? (Float(d[o]) - 128) / 128 : Float(Int8(bitPattern: d[o])) / 128
        }
        self.init(name: name, samples: m, hz: hz, loop: false)
    }
}

/// A cast member.
final class CastMember {
    enum Kind: Int { case nothing = 0, bitmap, filmLoop, text, palette, picture, sound, button, shape, movie, video, script, rtf, ole, transition }
    let num: Int
    let kind: Kind
    let name: String
    let fileName: String?   // the loose file with the contents of a video
    let flags: Int
    let spec: Bytes
    let resID: Int
    let scriptID: Int   // Director 4: entry in the script context
    unowned let file: RIFXFile
    var rect = Rect()
    var regX = 0, regY = 0
    var text = "" { didSet { if text != oldValue { version += 1; if shared { movie?.player.sharedTexts[num] = text } } } }
    var shared = false   // from SHARED.DIR, the cast that all the movies have in common
    var textColor: Int? { didSet { version += 1 } }
    var version = 0
    var scriptDisabled = false
    weak var movie: Movie?

    init(num: Int, resID: Int, file: RIFXFile, d4: Bool = false) {
        self.num = num; self.resID = resID; self.file = file
        let c = file.chunk(resID)
        let il: Int, info: Bytes
        if d4 {
            // The type is the first byte of the data, followed by a byte of flags.
            let sl = c.u16(0)
            il = c.u32(2); info = c.sub(6 + sl, il)
            kind = sl > 0 ? Kind(rawValue: c.u8(6)) ?? .nothing : .nothing
            spec = c.sub(8, sl - 2)
        } else {
            il = c.u32(4); info = c.sub(12, il)
            kind = Kind(rawValue: c.u32(0)) ?? .nothing
            spec = c.sub(12 + il, c.u32(8))
        }
        flags = il > 16 ? info.u32(12) : 0
        scriptID = d4 && il >= 20 ? info.u32(16) : 0
        var n = "", loose: String?
        if il > 20 {
            let o = info.u32(0), entries = info.u16(o), base = o + 2 + 4 * entries + 4
            if entries > 1 {
                let a = info.u32(o + 2 + 4), p = base + a
                let end = entries > 2 ? info.u32(o + 2 + 8) : info.u32(o + 2 + 4 * entries)
                if end > a { n = info.text(p + 1, info.u8(p)) }
                if kind == .video, entries > 3 { let q = info.u32(o + 14), f = info.text(base + q + 1, info.u8(base + q)); if info.u32(o + 18) > q, !f.isEmpty { loose = f } }
            }
        }
        name = n; fileName = loose
        switch kind {
        case .bitmap:
            rect = readRect(2); regY = spec.i16(18) - rect.t; regX = spec.i16(20) - rect.l
        case .filmLoop:
            rect = readRect(0); regX = rect.w / 2; regY = rect.h / 2
        case .shape: rect = readRect(2)
        case .video: rect = readRect(0); regX = rect.w / 2; regY = rect.h / 2
        case .text, .button:
            rect = readRect(14)
            if let s = file.child(resID, "STXT") { text = s.text(s.u32(0), s.u32(4)).replacingOccurrences(of: "\r", with: "\n") }
        default: break
        }
    }
    /// Director's "duplicate": the same contents in another place of the cast.
    func copy(to n: Int, d4: Bool) -> CastMember {
        let m = CastMember(num: n, resID: resID, file: file, d4: d4)
        m.text = text; m.textColor = textColor; m.regX = regX; m.regY = regY; m.movie = movie; m.moved = moved; m.alignment = alignment; m.origin = origin ?? num
        return m
    }
    var origin: Int?, moved = false   // what has to be saved
    var alignment: Int? { didSet { version += 1 } }   // set by scripts: 0 left, 1 center, -1 right
    /// A video on top of everything else, whatever its channel.
    var directToStage: Bool { spec.u32(8) & 0x20 != 0 }
    var loops: Bool { spec.u32(8) & 0x10 != 0 }
    var startsPaused: Bool { spec.u32(8) & 0x200 != 0 }
    private func readRect(_ o: Int) -> Rect { Rect(l: spec.i16(o + 2), t: spec.i16(o), r: spec.i16(o + 6), b: spec.i16(o + 4)) }

    lazy var pixmap: Pixmap8? = {
        guard kind == .bitmap, rect.w > 0, rect.h > 0, let d = file.child(resID, "BITD") else { return nil }
        let rowBytes = spec.u16(0) & 0x3fff, w = rect.w, h = rect.h
        let bits = spec.u16(0) & 0x8000 != 0 ? spec.u8(23) : 1
        let total = rowBytes * h, colors = movie?.colors ?? .mac
        var raw = [UInt8](); raw.reserveCapacity(total)
        if d.count >= total { raw = Array(d.d[0..<total]) } else {
            var i = 0
            while i < d.count && raw.count < total {
                let n = Int(d.d[i]); i += 1
                if n < 128 { let f = min(i + n + 1, d.count); raw.append(contentsOf: d.d[i..<f]); i = f }
                else if i < d.count { raw.append(contentsOf: repeatElement(d.d[i], count: 257 - n)); i += 1 }
            }
            while raw.count < total { raw.append(0) }
        }
        var px = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                if bits == 16 {
                    // The high bytes of the row come first, then the low ones.
                    if rowBytes >= 2 * w { let v = Int(raw[y * rowBytes + x]) << 8 | Int(raw[y * rowBytes + w + x]); px[y * w + x] = colors.nearest((v >> 10 & 31) * 255 / 31, (v >> 5 & 31) * 255 / 31, (v & 31) * 255 / 31) }
                } else if bits == 1 { if raw[y * rowBytes + (x >> 3)] & (0x80 >> UInt8(x & 7)) != 0 { px[y * w + x] = 255 } }
                else if x < rowBytes { px[y * w + x] = raw[y * rowBytes + x] }
            }
        }
        return Pixmap8(w: w, h: h, px: px, oneBit: bits == 1)
    }()

    lazy var sound: Sound? = {
        guard kind == .sound, let s = file.child(resID, "snd ") else { return nil }
        var p: Int
        if s.u16(0) == 1 { p = 4 + 6 * s.u16(2) } else { p = 4 }
        let nCmd = s.u16(p); p += 2
        var header = -1
        for i in 0..<nCmd where [0x50, 0x51].contains(s.u16(p + 8 * i) & 0x7fff) { header = s.u32(p + 8 * i + 4) }
        guard header >= 0 else { return nil }
        let hz = Double(s.u32(header + 8)) / 65536, encoding = s.u8(header + 20)
        var n = s.u32(header + 4), channels = 1, bits = 8, data = header + 22
        if encoding == 0xff { channels = max(1, n); n = s.u32(header + 22); bits = s.u16(header + 48); data = header + 64 }
        else if encoding != 0 { return nil }
        var m = [Float](); m.reserveCapacity(n)
        for i in 0..<n {
            if bits == 16 {
                let o = data + i * channels * 2; if o + 1 >= s.count { break }
                m.append(Float(s.i16(o)) / 32768)
            } else {
                let o = data + i * channels; if o >= s.count { break }
                m.append((Float(s.d[o]) - 128) / 128)
            }
        }
        return m.isEmpty || hz < 1000 ? nil : Sound(name: name, samples: m, hz: hz, loop: flags & 16 == 0)
    }()

    lazy var loop: Score? = file.child(resID, "SCVW").map { Score($0) }
    lazy var style: Bytes? = file.child(resID, "STXT")
}

/// A sprite's data in one frame.
struct SpriteData: Hashable, Codable {
    var kind = 0, ink = 0, stretched = false
    var member = 0, script = 0
    var fg = 255, bg = 0
    var x = 0, y = 0, w = 0, h = 0
    var moveable = false
    var thickness = 0
}

struct Frame {
    var script = 0, sound1 = 0, sound2 = 0, transition = 0, tempo = 0
    var sprites: [SpriteData] = []
    // Director 4 keeps these in the frame instead of using cast members.
    var palette = 0, effect = 0, effectTime = 0, effectBlock = 1
}

/// The score: delta-compressed frames.
final class Score {
    private(set) var frames: [Frame] = []
    init(_ c: Bytes) {
        // Some movies declare 0 frames, or fewer than they have: then the length of the data decides.
        let size = c.u16(14), d4 = size == 20, channels = c.u16(16), total = c.u32(8) > 0 && !d4 ? c.u32(8) : 100_000
        guard size == 24 || d4 else { return }
        var buf = [UInt8](repeating: 0, count: size * max(channels, 2))
        var p = max(c.u32(4), 18)
        while p + 2 <= c.count && frames.count < total {
            let n = c.u16(p), end = min(p + n, c.count)
            if n < 2 { break }
            p += 2
            while p + 4 <= end {
                let l = c.u16(p), o = c.u16(p + 2); p += 4
                for i in 0..<l where o + i < buf.count { buf[o + i] = UInt8(c.u8(p + i)) }
                p += l
            }
            p = end
            let b = Bytes(buf)
            if d4 { frames.append(Score.frame4(b, channels)); continue }
            var f = Frame(script: b.u16(2), sound1: b.u16(6), sound2: b.u16(10), transition: b.u16(14), tempo: b.u8(21))
            for s in 0..<max(0, channels - 2) {
                let o = 48 + 24 * s
                var d = SpriteData()
                d.kind = b.u8(o); d.ink = b.u8(o + 1) & 63; d.stretched = b.u8(o + 1) & 0x80 != 0
                d.member = b.u16(o + 4); d.script = b.u16(o + 8)
                d.fg = b.u8(o + 10); d.bg = b.u8(o + 11)
                d.y = b.i16(o + 12); d.x = b.i16(o + 14); d.h = b.i16(o + 16); d.w = b.i16(o + 18)
                d.moveable = b.u8(o + 20) & 0x80 != 0; d.thickness = b.u8(o + 22) & 3
                if d.kind == 0 { d.member = 0 }
                f.sprites.append(d)
            }
            frames.append(f)
        }
    }
    /// Director 4: 20 bytes per channel, two of them for the frame itself.
    private static func frame4(_ b: Bytes, _ channels: Int) -> Frame {
        var f = Frame(script: b.u16(16), sound1: b.u16(6), sound2: b.u16(8), tempo: b.u8(4))
        f.effect = b.u8(5); f.effectTime = (b.u8(2) & 127) * 250; f.effectBlock = max(1, b.u8(3)); f.palette = b.i16(20)
        for s in 0..<max(0, channels - 2) {
            let o = 40 + 20 * s
            var d = SpriteData()
            d.kind = b.u8(o + 1); d.fg = b.u8(o + 2); d.bg = b.u8(o + 3); d.thickness = b.u8(o + 4) & 3
            d.ink = b.u8(o + 5) & 63; d.stretched = b.u8(o + 5) & 0x80 != 0
            d.member = d.kind == 0 ? 0 : b.u16(o + 6); d.script = b.u16(o + 16)
            d.y = b.i16(o + 8); d.x = b.i16(o + 10); d.h = b.i16(o + 12); d.w = b.i16(o + 14)
            d.moveable = b.u8(o + 18) & 0x80 != 0
            f.sprites.append(d)
        }
        return f
    }
}
