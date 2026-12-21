import Foundation

/// A game chosen by the user: its projector (.EXE) or a movie (.DIR/.DXR).
public struct Game {
    public let title: String
    public let folder: URL
    let data: [UInt8]
    let base: Int
    let name: String

    public enum Failure: Error, Equatable { case unreadable, notDirector, version(Int), noGameInFolder }

    /// Also accepts a folder or a CD, and looks for the projector inside.
    public init(opening u: URL) throws {
        var dir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: u.path, isDirectory: &dir) else { throw Failure.unreadable }
        if dir.boolValue {
            // First the folder itself, then one level down.
            let files = { (u: URL) in ((try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent } }
            let top = files(u), below = top.filter { $0.hasDirectoryPath }.prefix(200).flatMap(files)
            for e in top + below where e.pathExtension.uppercased() == "EXE" { if let game = try? Game(opening: e) { self = game; return } }
            throw Failure.noGameInFolder
        }
        guard let d = try? Data(contentsOf: u) else { throw Failure.unreadable }
        let b = [UInt8](d)
        guard let p = Game.findMovie(b), let a = RIFXFile(b, base: p), let cf = a.last("VWCF") else { throw Failure.notDirector }
        let v = cf.u16(36)
        guard (0x45b..<0x4c2).contains(v) else { throw Failure.version(v) }
        data = b; base = p; folder = u.deletingLastPathComponent()
        name = u.lastPathComponent.uppercased(); title = u.deletingPathExtension().lastPathComponent
    }
    /// Projectors carry their first movie inside the executable.
    static func findMovie(_ b: [UInt8]) -> Int? {
        let be = Array("RIFX".utf8), le = Array("XFIR".utf8), mv = Array("MV93".utf8), vm = Array("39VM".utf8)
        return b.withUnsafeBufferPointer { p in
            var i = 0
            while i + 12 <= p.count {
                if p[i] == be[0] || p[i] == le[0] {
                    for (c, t) in [(be, mv), (le, vm)] where (0..<4).allSatisfy({ p[i + $0] == c[$0] && p[i + 8 + $0] == t[$0] }) { return i }
                }
                i += 1
            }
            return nil
        }
    }
    /// Marketing version of Director for an internal version number.
    public static func version(_ v: Int) -> String {
        switch v { case ..<0x45b: return "3"; case ..<0x4b1: return "4"; case ..<0x4c2: return "5"; case ..<0x4c8: return "6"; default: return "7+" }
    }
}
