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

struct Rect: Equatable {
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

/// A cast member.
final class CastMember {
    enum Kind: Int { case nothing = 0, bitmap, filmLoop, text, palette, picture, sound, button, shape, movie, video, script, rtf, ole, transition }
    let num: Int
    let kind: Kind
    let name: String
    let flags: Int
    let spec: Bytes
    let resID: Int
    unowned let file: RIFXFile
    var rect = Rect()
    var regX = 0, regY = 0
    var text = "" { didSet { if text != oldValue { version += 1 } } }
    var textColor: Int? { didSet { version += 1 } }
    var version = 0
    var scriptDisabled = false

    init(num: Int, resID: Int, file: RIFXFile) {
        self.num = num; self.resID = resID; self.file = file
        let c = file.chunk(resID)
        kind = Kind(rawValue: c.u32(0)) ?? .nothing
        let il = c.u32(4), info = c.sub(12, il)
        spec = c.sub(12 + il, c.u32(8))
        flags = il > 16 ? info.u32(12) : 0
        var n = ""
        if il > 20 {
            let o = info.u32(0), entries = info.u16(o), base = o + 2 + 4 * entries + 4
            if entries > 1 {
                let a = info.u32(o + 2 + 4), p = base + a
                let end = entries > 2 ? info.u32(o + 2 + 8) : info.u32(o + 2 + 4 * entries)
                if end > a { n = info.text(p + 1, info.u8(p)) }
            }
        }
        name = n
        switch kind {
        case .bitmap:
            rect = readRect(2); regY = spec.i16(18) - rect.t; regX = spec.i16(20) - rect.l
        case .filmLoop:
            rect = readRect(0); regX = rect.w / 2; regY = rect.h / 2
        case .shape: rect = readRect(2)
        case .text, .button:
            rect = readRect(14)
            if let s = file.child(resID, "STXT") { text = s.text(s.u32(0), s.u32(4)).replacingOccurrences(of: "\r", with: "\n") }
        default: break
        }
    }
    private func readRect(_ o: Int) -> Rect { Rect(l: spec.i16(o + 2), t: spec.i16(o), r: spec.i16(o + 6), b: spec.i16(o + 4)) }

    lazy var pixmap: Pixmap8? = {
        guard kind == .bitmap, rect.w > 0, rect.h > 0, let d = file.child(resID, "BITD") else { return nil }
        let rowBytes = spec.u16(0) & 0x3fff, w = rect.w, h = rect.h
        let bits = spec.u16(0) & 0x8000 != 0 ? spec.u8(23) : 1
        let total = rowBytes * h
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
                if bits == 1 { if raw[y * rowBytes + (x >> 3)] & (0x80 >> UInt8(x & 7)) != 0 { px[y * w + x] = 255 } }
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
        for i in 0..<nCmd where s.u16(p + 8 * i) & 0x7fff == 0x51 { header = s.u32(p + 8 * i + 4) }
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
struct SpriteData: Equatable {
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
}

/// The score: delta-compressed frames.
final class Score {
    private(set) var frames: [Frame] = []
    init(_ c: Bytes) {
        // Some movies declare 0 frames: then the length of the data decides.
        let size = c.u16(14), channels = c.u16(16), total = c.u32(8) > 0 ? c.u32(8) : 100_000
        guard size == 24 else { return }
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
}
