import Foundation

/// Safe big-endian reads: out of range returns 0.
public struct Bytes {
    let d: [UInt8]
    let mac: Bool   // its texts use the Mac character set
    init(_ d: [UInt8], mac: Bool = false) { self.d = d; self.mac = mac }
    var count: Int { d.count }
    func u8(_ o: Int) -> Int { o >= 0 && o < d.count ? Int(d[o]) : 0 }
    func u16(_ o: Int) -> Int { u8(o) << 8 | u8(o + 1) }
    func i16(_ o: Int) -> Int { Int(Int16(truncatingIfNeeded: u16(o))) }
    func u32(_ o: Int) -> Int { u16(o) << 16 | u16(o + 2) }
    func i32(_ o: Int) -> Int { Int(Int32(truncatingIfNeeded: u32(o))) }
    func sub(_ o: Int, _ n: Int) -> Bytes {
        let a = max(0, min(o, d.count)), b = max(a, min(o + n, d.count))
        return Bytes(Array(d[a..<b]), mac: mac)
    }
    func text(_ o: Int, _ n: Int) -> String { mac ? macText(sub(o, n).d) : windowsText(sub(o, n).d) }
}

private func macText(_ b: [UInt8]) -> String { String(bytes: b.prefix(b.count - b.reversed().prefix { $0 == 0 }.count), encoding: .macOSRoman) ?? windowsText(b) }
func windowsText(_ b: [UInt8]) -> String {
    var b = b
    while b.last == 0 { b.removeLast() }
    return String(bytes: b, encoding: .windowsCP1252) ?? String(b.map { Character(UnicodeScalar($0)) })
}

/// RIFX container of a Director 4/5 movie.
final class RIFXFile {
    private(set) var b: Bytes
    private(set) var res: [(tag: String, len: Int, off: Int)] = []
    private(set) var children: [Int: [String: Int]] = [:]

    /// `base`: where the movie starts inside `data` (not 0 in .EXE projectors).
    /// Movies saved on Windows have a little-endian index; the contents are always big-endian.
    init?(_ data: [UInt8], base: Int = 0) {
        b = Bytes(data)
        let le = b.tag(base) == "XFIR", b = self.b
        func tag(_ o: Int) -> String { let t = b.tag(o); return le ? String(t.reversed()) : t }
        func u16(_ c: Bytes, _ o: Int) -> Int { le ? c.u8(o) | c.u8(o + 1) << 8 : c.u16(o) }
        func u32(_ c: Bytes, _ o: Int) -> Int { le ? u16(c, o) | u16(c, o + 2) << 16 : c.u32(o) }
        guard tag(base) == "RIFX", tag(base + 12) == "imap" else { return nil }
        let mm = u32(b, base + 24)
        guard tag(mm) == "mmap" else { return nil }
        let hl = u16(b, mm + 8), el = u16(b, mm + 10), used = u32(b, mm + 16)
        guard el >= 12, used < 1_000_000 else { return nil }
        for i in 0..<used {
            let o = mm + 8 + hl + i * el
            res.append((tag(o), u32(b, o + 4), u32(b, o + 8)))
        }
        for i in all("KEY*") {
            let k = chunk(i), es = u16(k, 0)
            for j in 0..<min(u32(k, 8), k.count / max(es, 1)) {
                let p = 12 + j * es, t = k.tag(p + 8)
                children[u32(k, p + 4), default: [:]][le ? String(t.reversed()) : t] = u32(k, p)
            }
        }
        // Director 4 on the Mac wrote its own character set; Director 5 games are fine with the Windows one.
        if !le, let v = last("VWCF")?.u16(36), v < 0x4b1 { self.b = Bytes(data, mac: true) }
    }
    func all(_ t: String) -> [Int] { res.indices.filter { res[$0].tag == t && res[$0].len > 0 } }
    func last(_ t: String) -> Bytes? { all(t).last.map(chunk) }
    func chunk(_ i: Int) -> Bytes {
        guard res.indices.contains(i) else { return Bytes([]) }
        return b.sub(res[i].off + 8, res[i].len)
    }
    func child(_ parent: Int, _ t: String) -> Bytes? {
        guard let i = children[parent]?[t], res.indices.contains(i), res[i].tag == t, res[i].len > 0 else { return nil }
        return chunk(i)
    }
}

extension Bytes {
    func tag(_ o: Int) -> String { String((0..<4).map { Character(UnicodeScalar(UInt8(u8(o + $0)))) }) }
}
