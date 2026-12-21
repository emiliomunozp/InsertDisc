import Foundation

/// A QuickTime movie of the nineties: 8-bit pictures compressed with "Graphics" (smc) or "Animation" (rle), and plain sound.
/// Nothing in today's systems reads them any more, so both decoders are here.
final class VideoFile {
    struct Picture { let from: Int, size: Int, key: Bool }
    let w: Int, h: Int
    let duration: Double          // seconds
    let pictures: [Picture]
    let montage: [(at: Double, picture: Int)]   // when each one is shown
    let sound: Sound?
    let colors: Colors
    fileprivate let data: [UInt8], codec: String

    init?(_ d: [UInt8], name: String) {
        let b = Bytes(d)
        func atoms(_ from: Int, _ to: Int) -> [(tag: String, from: Int, to: Int)] {
            var r: [(String, Int, Int)] = [], p = from
            while p + 8 <= to {
                let n = b.u32(p), end = n == 0 ? to : p + n
                if n != 0 && n < 8 { break }
                r.append((b.tag(p + 4), p + 8, min(end, to)))
                p = end
            }
            return r
        }
        func find(_ path: [String], _ from: Int, _ to: Int) -> (Int, Int)? {
            guard let t = path.first else { return (from, to) }
            for a in atoms(from, to) where a.tag == t { if let r = find(Array(path.dropFirst()), a.from, a.to) { return r } }
            return nil
        }
        /// Where each sample is: its offset, its size and its time in units of the track.
        func samples(_ s: Int, _ e: Int, fixed: Int? = nil) -> [(off: Int, size: Int, at: Int)] {
            guard let (co, coEnd) = find(["stco"], s, e), let (sc, _) = find(["stsc"], s, e), let (sz, _) = find(["stsz"], s, e) else { return [] }
            let chunks = min(b.u32(co + 4), (coEnd - co) / 4), runs = b.u32(sc + 4), same = b.u32(sz + 4), total = b.u32(sz + 8)
            var r: [(off: Int, size: Int, at: Int)] = [], run = 0, n = 0
            for c in 0..<chunks {
                while run + 1 < runs, b.u32(sc + 8 + 12 * (run + 1)) <= c + 1 { run += 1 }
                let many = b.u32(sc + 8 + 12 * run + 4)
                var o = b.u32(co + 8 + 4 * c)
                // Sound: the whole chunk at once, as its samples are a byte or two each.
                if let fixed { let k = min(many, total - n); if k > 0 { r.append((o, k * fixed, n)); n += k }; continue }
                for _ in 0..<many where n < total { let z = same != 0 ? same : b.u32(sz + 12 + 4 * n); r.append((o, z, 0)); o += z; n += 1 }
            }
            if fixed == nil, let (tt, _) = find(["stts"], s, e) {
                var i = 0, t = 0
                for k in 0..<b.u32(tt + 4) { for _ in 0..<b.u32(tt + 8 + 8 * k) where i < r.count { r[i].at = t; t += b.u32(tt + 12 + 8 * k); i += 1 } }
            }
            return r
        }
        /// The montage of a track: pieces of it, one after another, with gaps (from < 0). In seconds.
        func edits(_ t: (tag: String, from: Int, to: Int), _ movie: Double, _ scale: Double) -> [(from: Double, long: Double)] {
            guard let (e, end) = find(["edts", "elst"], t.from, t.to) else { return [(0, .infinity)] }
            let r = (0..<min(b.u32(e + 4), (end - e - 8) / 12)).map { (from: Double(b.i32(e + 12 + 12 * $0)) / scale, long: Double(b.u32(e + 8 + 12 * $0)) / movie) }
            return r.isEmpty ? [(0, .infinity)] : r
        }
        guard let (mo, me) = find(["moov"], 0, d.count), let (mh, _) = find(["mvhd"], mo, me), b.u32(mh + 12) > 0 else { return nil }
        let unit = Double(b.u32(mh + 12)), long = Double(b.u32(mh + 16)) / unit
        var size = (0, 0), pictures: [Picture] = [], montage: [(at: Double, picture: Int)] = [], codec = "", colors = Colors.mac, tracks: [([Float], Double)] = []
        for t in atoms(mo, me) where t.tag == "trak" {
            guard let (md, mde) = find(["mdia", "mdhd"], t.from, t.to), mde - md >= 20, let (hd, _) = find(["mdia", "hdlr"], t.from, t.to),
                  let (s, e) = find(["mdia", "minf", "stbl"], t.from, t.to), let (sd, sde) = find(["stsd"], s, e) else { continue }
            let scale = Double(max(1, b.u32(md + 12))), q = sd + 8   // the only sample description
            switch b.tag(hd + 8) {
            case "vide" where pictures.isEmpty:
                codec = b.tag(q + 4); size = (b.u16(q + 32), b.u16(q + 34))
                guard codec == "smc " || codec == "rle ", b.u16(q + 82) == 8, size.0 > 0, size.1 > 0, size.0 <= 2048, size.1 <= 2048 else { return nil }
                // Table 0 comes in the file; -1 is the one of the system.
                if b.i16(q + 84) == 0, sde >= q + 94 {
                    let n = min(255, b.u16(q + 92))
                    var rgb = Colors.mac.rgb
                    for i in 0...n { let o = q + 94 + 8 * i, k = b.u16(q + 90) & 0x8000 != 0 ? i : b.u16(o) & 255; rgb[k] = (UInt8(b.u8(o + 2)), UInt8(b.u8(o + 4)), UInt8(b.u8(o + 6))) }
                    colors = Colors(rgb)
                }
                var keys: Set<Int>?
                if let (k, _) = find(["stss"], s, e) { keys = Set((0..<min(b.u32(k + 4), 100_000)).map { b.u32(k + 8 + 4 * $0) - 1 }) }
                let all = samples(s, e)
                pictures = all.enumerated().map { i, x in Picture(from: x.off, size: x.size, key: i == 0 || keys?.contains(i) ?? true) }
                var now = 0.0
                for x in edits(t, unit, scale) {
                    if x.from >= 0 {
                        for (i, p) in all.enumerated() {
                            let a = Double(p.at) / scale, z = i + 1 < all.count ? Double(all[i + 1].at) / scale : .infinity
                            if z > x.from + 1e-6, a < x.from + x.long - 1e-6 { montage.append((now + max(0, a - x.from), i)) }
                        }
                    }
                    now += x.long
                }
            case "soun":
                let kind = b.tag(q + 4), channels = max(1, b.u16(q + 24)), bytes = b.u16(q + 26) == 16 ? 2 : 1, hz = Double(b.u32(q + 32)) / 65536
                guard ["raw ", "twos"].contains(kind), hz >= 1000 else { continue }
                var o: [Float] = []
                for c in samples(s, e, fixed: channels * bytes) {
                    for p in stride(from: c.off, to: min(c.off + c.size, d.count - bytes + 1), by: channels * bytes) {
                        o.append(bytes == 2 ? Float(b.i16(p)) / 32768 : kind == "raw " ? (Float(d[p]) - 128) / 128 : Float(Int8(bitPattern: d[p])) / 128)
                    }
                }
                let cut = edits(t, unit, scale)
                if cut.count > 1 || cut[0].from > 0 {
                    let whole = o
                    o = []
                    for x in cut {
                        let n = Int(min(x.long, 3600) * hz)
                        if x.from < 0 { o += [Float](repeating: 0, count: n); continue }
                        let k = min(whole.count, Int(x.from * hz)), e = min(whole.count, k + n)
                        o += whole[k..<e] + [Float](repeating: 0, count: x.long < 3600 ? n - (e - k) : 0)
                    }
                }
                if !o.isEmpty { tracks.append((o, hz)) }
            default: break
            }
        }
        guard !montage.isEmpty else { return nil }
        w = size.0; h = size.1; duration = long; self.pictures = pictures; self.montage = montage; self.codec = codec; self.colors = colors; data = d
        // Several sound tracks play at once.
        if var (mix, hz) = tracks.first {
            hz = max(hz, 1000)
            for (o, z) in tracks.dropFirst() {
                let long = Int(Double(o.count) * hz / z); if long > mix.count { mix += [Float](repeating: 0, count: long - mix.count) }
                for i in mix.indices { let k = Int(Double(i) * z / hz); if k < o.count { mix[i] = max(-1, min(1, mix[i] + o[k])) } }
            }
            sound = Sound(name: name, samples: mix, hz: hz, loop: false)
        } else { sound = nil }
    }
}

extension Sound {
    /// The rest of the sound from a given second on.
    func tail(from s: Double) -> Sound? {
        let k = Int(s * hz)
        if k <= 0 { return self }
        return k < samples.count ? Sound(name: name, samples: Array(samples[k...]), hz: hz, loop: false) : nil
    }
}

/// Draws the pictures of a video one after another: most of them only say what changes from the one before.
final class VideoDecoder {
    let file: VideoFile
    private(set) var shown = -1
    private(set) var px: [UInt8]
    private var pairs = [UInt8](repeating: 0, count: 512), fours = [UInt8](repeating: 0, count: 1024), eights = [UInt8](repeating: 0, count: 2048)
    init(_ f: VideoFile) { file = f; px = [UInt8](repeating: 0, count: f.w * f.h) }

    func index(at t: Double) -> Int {
        var a = 0, b = file.montage.count
        while b - a > 1 { let m = (a + b) / 2; if file.montage[m].at <= t + 1e-6 { a = m } else { b = m } }
        return file.montage[a].picture
    }
    /// Leaves in `px` the picture for that moment. False if it was already there.
    func show(at t: Double) -> Bool {
        let n = index(at: t)
        if n == shown { return false }
        go(to: n)
        return true
    }
    func go(to n: Int) {
        // Start from the last complete picture, unless going on from here is shorter.
        let key = (0...n).last { file.pictures[$0].key } ?? 0
        for i in (shown < n && shown >= key ? shown + 1 : key)...n {
            let p = file.pictures[i]
            if file.codec == "smc " { graphics(p.from, p.from + p.size) } else { animation(p.from, p.from + p.size) }
        }
        shown = n
    }

    /// Apple Graphics: blocks of 4×4 made of 1, 2, 4, 8 or 16 colors, with the last sets of colors remembered.
    private func graphics(_ from: Int, _ to: Int) {
        let b = Bytes(file.data), w = file.w, h = file.h, across = (w + 3) / 4, total = across * ((h + 3) / 4), end = min(to, b.count)
        var p = from + 4, block = 0, twos = 0, quads = 0, octets = 0
        func set(_ n: Int, _ x: Int, _ y: Int, _ v: UInt8) { let a = n % across * 4 + x, c = n / across * 4 + y; if a < w, c < h { px[c * w + a] = v } }
        func copy(_ s: Int, _ d: Int) {
            guard s >= 0 else { return }
            for y in 0..<4 { for x in 0..<4 { let a = s % across * 4 + x, c = s / across * 4 + y; if a < w, c < h { set(d, x, y, px[c * w + a]) } } }
        }
        while p < end, block < total {
            let op = b.u8(p); p += 1
            var n = (op & 15) + 1
            // In these the count can also come in a byte of its own.
            if op < 0x80, op & 0x10 != 0 { n = b.u8(p) + 1; p += 1 }
            func table(_ store: inout [UInt8], _ next: inout Int, _ size: Int) -> Int {
                if op & 0x10 != 0 { p += 1; return b.u8(p - 1) * size }
                let k = next * size
                for i in 0..<size { store[k + i] = UInt8(b.u8(p + i)) }
                p += size; next = (next + 1) & 255
                return k
            }
            switch op >> 4 {
            case 0, 1: block += n
            case 2, 3: for _ in 0..<n where block < total { copy(block - 1, block); block += 1 }
            case 4, 5: for _ in 0..<n * 2 where block < total { copy(block - 2, block); block += 1 }
            case 6, 7:
                let v = UInt8(b.u8(p)); p += 1
                for _ in 0..<n where block < total { for i in 0..<16 { set(block, i & 3, i >> 2, v) }; block += 1 }
            case 8, 9:
                let k = table(&pairs, &twos, 2)
                for _ in 0..<n where block < total {
                    let f = b.u16(p); p += 2
                    for i in 0..<16 { set(block, i & 3, i >> 2, pairs[k + (f >> (15 - i) & 1)]) }
                    block += 1
                }
            case 10, 11:
                let k = table(&fours, &quads, 4)
                for _ in 0..<n where block < total {
                    let f = b.u32(p); p += 4
                    for i in 0..<16 { set(block, i & 3, i >> 2, fours[k + (f >> (30 - 2 * i) & 3)]) }
                    block += 1
                }
            case 12, 13:
                let k = table(&eights, &octets, 8)
                for _ in 0..<n where block < total {
                    // 48 bits: three groups of 12 and, in the low nibble of each word, the last one.
                    let x = b.u16(p), y = b.u16(p + 2), z = b.u16(p + 4); p += 6
                    let f = (x & 0xfff0) << 8 | y >> 4, g = (z & 0xfff0) << 8 | (x & 15) << 8 | (y & 15) << 4 | z & 15
                    for i in 0..<16 { set(block, i & 3, i >> 2, eights[k + ((i < 8 ? f : g) >> (21 - 3 * (i & 7)) & 7)]) }
                    block += 1
                }
            case 14:
                for _ in 0..<n where block < total { for i in 0..<16 { set(block, i & 3, i >> 2, UInt8(b.u8(p + i))) }; p += 16; block += 1 }
            default: return
            }
        }
    }

    /// Apple Animation: runs along each line, in groups of four pixels.
    private func animation(_ from: Int, _ to: Int) {
        let b = Bytes(file.data), w = file.w, h = file.h, end = min(to, b.count)
        guard to - from >= 8 else { return }
        var p = from + 6, y = 0, last = h
        if b.u16(from + 4) & 8 != 0 { y = b.u16(p); last = min(h, y + b.u16(p + 4)); p += 8 }
        while y < last, p < end {
            var x = (b.u8(p) - 1) * 4; p += 1
            func put(_ v: Int) { if x >= 0, x < w { px[y * w + x] = UInt8(v) }; x += 1 }
            while p < end {
                let c = Int(Int8(truncatingIfNeeded: b.u8(p))); p += 1
                if c == -1 { break }
                if c == 0 { x += (b.u8(p) - 1) * 4; p += 1 }
                else if c < 0 { for _ in 0..<(-c) { for i in 0..<4 { put(b.u8(p + i)) } }; p += 4 }
                else { for i in 0..<c * 4 { put(b.u8(p + i)) }; p += c * 4 }
            }
            y += 1
        }
    }
}

/// A video on the stage: what is showing and whether it is moving.
final class VideoState {
    let member: Int, decoder: VideoDecoder
    private(set) var rate = 0.0
    private var origin = 0.0, position = 0.0   // the clock and the second of the video when it last started or stopped
    var frames = 0                             // frames of the score it has been in
    var touched = false                        // some script has taken charge of it
    init(member: Int, _ f: VideoFile) { self.member = member; decoder = VideoDecoder(f) }

    func time(_ now: Double) -> Double { min(decoder.file.duration, max(0, position + (now - origin) * rate)) }
    func isPlaying(_ now: Double) -> Bool { rate != 0 && time(now) < decoder.file.duration }
    func set(rate r: Double, _ now: Double) { position = time(now); origin = now; rate = r }
    func set(time t: Double, _ now: Double) { if !isPlaying(now) { rate = 0 }; position = max(0, min(t, decoder.file.duration)); origin = now }
}
