import Foundation

/// Un juego elegido por el usuario: su proyector (.EXE) o una película (.DIR/.DXR).
public struct Juego {
    public let titulo: String
    public let carpeta: URL
    let datos: [UInt8]
    let base: Int
    let nombre: String

    public enum Fallo: Error, Equatable { case ilegible, noEsDirector, version(Int), carpetaSinJuego }

    /// Admite también una carpeta o un CD: busca dentro el proyector.
    public init(abrir u: URL) throws {
        var dir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: u.path, isDirectory: &dir) else { throw Fallo.ilegible }
        if dir.boolValue {
            let dentro = ((try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension.uppercased() == "EXE" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            for e in dentro { if let j = try? Juego(abrir: e) { self = j; return } }
            throw Fallo.carpetaSinJuego
        }
        guard let d = try? Data(contentsOf: u) else { throw Fallo.ilegible }
        let b = [UInt8](d)
        guard let p = Juego.buscarPelicula(b), let a = ArchivoRIFX(b, base: p), let cf = a.ultimo("VWCF") else { throw Fallo.noEsDirector }
        let v = cf.u16(36)
        guard (0x4b1..<0x4c2).contains(v) else { throw Fallo.version(v) }
        datos = b; base = p; carpeta = u.deletingLastPathComponent()
        nombre = u.lastPathComponent.uppercased(); titulo = u.deletingPathExtension().lastPathComponent
    }
    /// Los proyectores llevan la primera película pegada dentro del ejecutable.
    static func buscarPelicula(_ b: [UInt8]) -> Int? {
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
    /// Nombre comercial de la versión de Director a partir del número interno.
    public static func version(_ v: Int) -> String {
        switch v { case ..<0x45b: return "3"; case ..<0x4b1: return "4"; case ..<0x4c2: return "5"; case ..<0x4c8: return "6"; default: return "7+" }
    }
}
