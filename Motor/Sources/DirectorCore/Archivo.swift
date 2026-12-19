import Foundation

/// Lectura segura big-endian: fuera de rango devuelve 0.
public struct Bytes {
    let d: [UInt8]
    init(_ d: [UInt8]) { self.d = d }
    var count: Int { d.count }
    func u8(_ o: Int) -> Int { o >= 0 && o < d.count ? Int(d[o]) : 0 }
    func u16(_ o: Int) -> Int { u8(o) << 8 | u8(o + 1) }
    func i16(_ o: Int) -> Int { Int(Int16(truncatingIfNeeded: u16(o))) }
    func u32(_ o: Int) -> Int { u16(o) << 16 | u16(o + 2) }
    func i32(_ o: Int) -> Int { Int(Int32(truncatingIfNeeded: u32(o))) }
    func sub(_ o: Int, _ n: Int) -> Bytes {
        let a = max(0, min(o, d.count)), b = max(a, min(o + n, d.count))
        return Bytes(Array(d[a..<b]))
    }
    func text(_ o: Int, _ n: Int) -> String { textoWindows(sub(o, n).d) }
}

func textoWindows(_ b: [UInt8]) -> String {
    var b = b
    while b.last == 0 { b.removeLast() }
    return String(bytes: b, encoding: .windowsCP1252) ?? String(b.map { Character(UnicodeScalar($0)) })
}

/// Contenedor RIFX de una película de Director 4/5.
final class ArchivoRIFX {
    let b: Bytes
    private(set) var res: [(tag: String, len: Int, off: Int)] = []
    private(set) var hijos: [Int: [String: Int]] = [:]

    init?(_ data: [UInt8]) {
        b = Bytes(data)
        guard tag(0) == "RIFX", tag(12) == "imap" else { return nil }
        let mm = b.u32(24)
        guard tag(mm) == "mmap" else { return nil }
        let hl = b.u16(mm + 8), el = b.u16(mm + 10), used = b.u32(mm + 16)
        guard el >= 12, used < 1_000_000 else { return nil }
        for i in 0..<used {
            let o = mm + 8 + hl + i * el
            res.append((tag(o), b.u32(o + 4), b.u32(o + 8)))
        }
        for i in todos("KEY*") {
            let k = chunk(i), es = k.u16(0)
            for j in 0..<min(k.u32(8), k.count / max(es, 1)) {
                let p = 12 + j * es
                hijos[k.u32(p + 4), default: [:]][k.tag(p + 8)] = k.u32(p)
            }
        }
    }
    private func tag(_ o: Int) -> String { b.tag(o) }
    func todos(_ t: String) -> [Int] { res.indices.filter { res[$0].tag == t && res[$0].len > 0 } }
    func ultimo(_ t: String) -> Bytes? { todos(t).last.map(chunk) }
    func chunk(_ i: Int) -> Bytes {
        guard res.indices.contains(i) else { return Bytes([]) }
        return b.sub(res[i].off + 8, res[i].len)
    }
    func hijo(_ padre: Int, _ t: String) -> Bytes? {
        guard let i = hijos[padre]?[t], res.indices.contains(i), res[i].tag == t, res[i].len > 0 else { return nil }
        return chunk(i)
    }
}

extension Bytes {
    func tag(_ o: Int) -> String { String((0..<4).map { Character(UnicodeScalar(UInt8(u8(o + $0)))) }) }
}
