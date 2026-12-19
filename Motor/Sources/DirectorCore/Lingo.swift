import Foundation

final class Lista { var v: [Valor]; init(_ v: [Valor]) { self.v = v } }
final class ListaProp { var k: [Valor] = []; var v: [Valor] = [] }
final class Objeto {
    let guion: Guion
    var props: [String: Valor] = [:]
    init(_ g: Guion) { guion = g; for p in g.props { props[p] = .vacio } }
}

indirect enum Valor {
    case vacio, int(Int), real(Double), texto(String), simbolo(String)
    case lista(Lista), prop(ListaProp), objeto(Objeto), guion(Guion)
    case miembro(Int, Pelicula), ventana(Ventana), escenario
    case args([Valor], Bool)

    var entero: Int {
        switch self {
        case .int(let i): return i
        case .real(let d): return d.isFinite ? Int(max(-9e15, min(9e15, d))) : 0
        case .texto(let s): return Int(s.trimmingCharacters(in: .whitespaces)) ?? Int(Double(s.trimmingCharacters(in: .whitespaces)) ?? 0)
        default: return 0
        }
    }
    var numero: Double {
        switch self {
        case .int(let i): return Double(i)
        case .real(let d): return d
        case .texto(let s): return Double(s.trimmingCharacters(in: .whitespaces)) ?? 0
        default: return 0
        }
    }
    var esNumero: Bool {
        switch self {
        case .int, .real, .vacio: return true
        case .texto(let s): return Double(s.trimmingCharacters(in: .whitespaces)) != nil
        default: return false
        }
    }
    var esReal: Bool {
        switch self {
        case .real: return true
        case .texto(let s): return Int(s.trimmingCharacters(in: .whitespaces)) == nil
        default: return false
        }
    }
    var cierto: Bool { numero != 0 }
    var cadena: String {
        switch self {
        case .vacio: return ""
        case .int(let i): return String(i)
        case .real(let d): return String(format: "%.4f", d)
        case .texto(let s), .simbolo(let s): return s
        case .lista(let l): return "[" + l.v.map(\.cadena).joined(separator: ", ") + "]"
        case .prop(let p): return "[" + zip(p.k, p.v).map { "\($0.cadena): \($1.cadena)" }.joined(separator: ", ") + "]"
        default: return "<\(self)>"
        }
    }
    static func bool(_ b: Bool) -> Valor { .int(b ? 1 : 0) }
    func igual(_ o: Valor) -> Bool {
        switch (self, o) {
        case (.simbolo(let a), .simbolo(let b)): return a.lowercased() == b.lowercased()
        case (.objeto(let a), .objeto(let b)): return a === b
        case (.lista(let a), .lista(let b)): return a.v.count == b.v.count && zip(a.v, b.v).allSatisfy { $0.igual($1) }
        case (.texto(let a), .texto(let b)): return a.lowercased() == b.lowercased()
        case (.vacio, .texto(let b)): return b.isEmpty
        case (.texto(let a), .vacio): return a.isEmpty
        default:
            if esNumero && o.esNumero { return numero == o.numero }
            return cadena.lowercased() == o.cadena.lowercased()
        }
    }
    func menor(_ o: Valor) -> Bool {
        if esNumero && o.esNumero { return numero < o.numero }
        return cadena.lowercased() < o.cadena.lowercased()
    }
}

struct Instruccion { let op: UInt8, v: Int, destino: Int }

final class Manejador {
    let nombre: String, args: [String], locales: [String]
    var codigo: [Instruccion] = []
    unowned let guion: Guion
    init(nombre: String, args: [String], locales: [String], guion: Guion) {
        self.nombre = nombre; self.args = args; self.locales = locales; self.guion = guion
    }
}

/// Un guion Lingo compilado (recurso «Lscr»).
final class Guion {
    let nombres: [String]
    private(set) var props: [String] = []
    private(set) var literales: [Valor] = []
    private(set) var lista: [Manejador] = []
    private(set) var porNombre: [String: Manejador] = [:]
    let miembro: Int

    static func leerNombres(_ c: Bytes) -> [String] {
        var o = c.u16(16), r = [String]()
        for _ in 0..<c.u16(18) { let l = c.u8(o); r.append(c.text(o + 1, l).lowercased()); o += 1 + l }
        return r
    }
    init(_ c: Bytes, nombres N: [String]) {
        nombres = N
        miembro = c.u32(44) & 0xffff
        func nm(_ i: Int) -> String { N.indices.contains(i) ? N[i] : "?\(i)" }
        props = (0..<c.u16(60)).map { nm(c.u16(c.u32(62) + 2 * $0)) }
        let lo = c.u32(80), ld = c.u32(88)
        for i in 0..<c.u16(78) {
            let t = c.u32(lo + 8 * i), o = c.u32(lo + 8 * i + 4)
            switch t {
            case 4: literales.append(.int(Int(Int32(truncatingIfNeeded: o))))
            case 1: literales.append(.texto(c.text(ld + o + 4, c.u32(ld + o))))
            default: literales.append(.vacio)
            }
        }
        let ho = c.u32(74)
        for i in 0..<c.u16(72) {
            let h = ho + 42 * i, co = c.u32(h + 8), fin = co + c.u32(h + 4)
            let m = Manejador(nombre: nm(c.u16(h)), args: (0..<c.u16(h + 12)).map { nm(c.u16(c.u32(h + 14) + 2 * $0)) },
                              locales: (0..<c.u16(h + 18)).map { nm(c.u16(c.u32(h + 20) + 2 * $0)) }, guion: self)
            var indice: [Int: Int] = [:], bruto: [(UInt8, Int, Int)] = []
            var p = co
            while p < fin {
                let q = p, b = c.u8(p); p += 1
                var v = 0
                if b >= 0xc0 { v = c.i32(p); p += 4 } else if b >= 0x80 { v = c.u16(p); p += 2 } else if b >= 0x40 { v = c.u8(p); p += 1 }
                let op = UInt8(b < 0x40 ? b : 0x40 + b % 0x40)
                if op == 0x41 || op == 0x6e {
                    if b < 0x80 { v = Int(Int8(truncatingIfNeeded: v)) } else if b < 0xc0 { v = Int(Int16(truncatingIfNeeded: v)) }
                }
                let d = op == 0x53 || op == 0x55 ? q + v : op == 0x54 ? q - v : 0
                indice[q] = bruto.count; bruto.append((op, v, d))
            }
            m.codigo = bruto.map { Instruccion(op: $0.0, v: $0.1, destino: $0.2 > 0 ? (indice[$0.2] ?? bruto.count) : 0) }
            lista.append(m); porNombre[m.nombre] = m
        }
    }
}

/// Intérprete de bytecode Lingo.
final class Interprete {
    unowned let j: Reproductor
    var globales: [String: Valor] = [:]
    private var profundidad = 0
    private var resultado: Valor = .vacio
    init(_ j: Reproductor) { self.j = j }

    private func buscarProp(_ me: Objeto?, _ n: String) -> Objeto? {
        var o = me
        while let x = o {
            if x.props[n] != nil { return x }
            if case .objeto(let a)? = x.props["ancestor"] { o = a } else { o = nil }
        }
        return nil
    }
    func metodo(_ o: Objeto, _ n: String) -> Manejador? {
        var x: Objeto? = o
        while let y = x {
            if let m = y.guion.porNombre[n] { return m }
            if case .objeto(let a)? = y.props["ancestor"] { x = a } else { x = nil }
        }
        return nil
    }

    @discardableResult
    func ejecutar(_ m: Manejador, _ argv: [Valor], me: Objeto? = nil) -> Valor {
        guard profundidad < 200 else { j.aviso("recursión excesiva en \(m.nombre)"); return .vacio }
        profundidad += 1; defer { profundidad -= 1 }
        var a = argv; while a.count < m.args.count { a.append(.vacio) }
        var loc = [Valor](repeating: .vacio, count: m.locales.count)
        var pila: [Valor] = []
        var contextos: [Pelicula] = []
        defer { if let c = contextos.first { j.contexto = c } }
        let g = m.guion, N = g.nombres, cod = m.codigo
        func pop() -> Valor { pila.popLast() ?? .vacio }
        func popArgs() -> ([Valor], Bool) { if case .args(let l, let r) = pop() { return (l, r) }; return ([], false) }
        func nom(_ i: Int) -> String { N.indices.contains(i) ? N[i] : "" }
        func arit(_ x: Valor, _ y: Valor, _ fi: (Int, Int) -> Int, _ fd: (Double, Double) -> Double) -> Valor {
            if case .lista(let l) = x {
                if case .lista(let r) = y { return .lista(Lista(zip(l.v, r.v).map { arit($0, $1, fi, fd) })) }
                return .lista(Lista(l.v.map { arit($0, y, fi, fd) }))
            }
            if case .prop(let l) = x {
                let n = ListaProp(); n.k = l.k; n.v = l.v.map { arit($0, y, fi, fd) }; return .prop(n)
            }
            if x.esReal || y.esReal { return .real(fd(x.numero, y.numero)) }
            return .int(fi(x.entero, y.entero))
        }
        var pc = 0
        while pc < cod.count && !j.parar {
            let i = cod[pc]; pc += 1
            switch i.op {
            case 0x01, 0x02: return resultadoFinal()
            case 0x03: pila.append(.int(0))
            case 0x04: let y = pop(), x = pop(); pila.append(arit(x, y, &*, *))
            case 0x05: let y = pop(), x = pop(); pila.append(arit(x, y, &+, +))
            case 0x06: let y = pop(), x = pop(); pila.append(arit(x, y, &-, -))
            case 0x07: let y = pop(), x = pop(); pila.append(arit(x, y, { $1 == 0 ? 0 : $0 / $1 }, { $1 == 0 ? 0 : $0 / $1 }))
            case 0x08: let y = pop(), x = pop(); pila.append(arit(x, y, { $1 == 0 ? 0 : $0 % $1 }, { $1 == 0 ? 0 : fmod($0, $1) }))
            case 0x09: let x = pop(); pila.append(x.esReal ? .real(-x.numero) : .int(-x.entero))
            case 0x0a: let y = pop(), x = pop(); pila.append(.texto(x.cadena + y.cadena))
            case 0x0b: let y = pop(), x = pop(); pila.append(.texto(x.cadena + " " + y.cadena))
            case 0x0c: let y = pop(), x = pop(); pila.append(.bool(x.menor(y)))
            case 0x0d: let y = pop(), x = pop(); pila.append(.bool(x.menor(y) || x.igual(y)))
            case 0x0e: let y = pop(), x = pop(); pila.append(.bool(!x.igual(y)))
            case 0x0f: let y = pop(), x = pop(); pila.append(.bool(x.igual(y)))
            case 0x10: let y = pop(), x = pop(); pila.append(.bool(y.menor(x)))
            case 0x11: let y = pop(), x = pop(); pila.append(.bool(y.menor(x) || x.igual(y)))
            case 0x12: let y = pop(), x = pop(); pila.append(.bool(x.cierto && y.cierto))
            case 0x13: let y = pop(), x = pop(); pila.append(.bool(x.cierto || y.cierto))
            case 0x14: pila.append(.bool(!pop().cierto))
            case 0x15: let y = pop(), x = pop(); pila.append(.bool(x.cadena.lowercased().contains(y.cadena.lowercased())))
            case 0x16: let y = pop(), x = pop(); pila.append(.bool(x.cadena.lowercased().hasPrefix(y.cadena.lowercased())))
            case 0x19, 0x1a:
                let y = pop().entero, x = pop().entero
                let c = j.contexto!
                if let p = c.rectSprite(x), let q = c.rectSprite(y) { pila.append(.bool(i.op == 0x1a ? p.dentro(q) : p.corta(q) != nil)) }
                else { pila.append(.int(0)) }
            case 0x1c:
                contextos.append(j.contexto)
                switch pop() {
                case .ventana(let v): if let p = v.pelicula { j.contexto = p }
                case .escenario: j.contexto = j.escena
                default: break
                }
            case 0x1d: if let c = contextos.popLast() { j.contexto = c }
            case 0x1e: pila.append(.lista(Lista(popArgs().0)))
            case 0x1f:
                let l = popArgs().0, p = ListaProp()
                for q in stride(from: 0, to: l.count - 1, by: 2) { p.k.append(l[q]); p.v.append(l[q + 1]) }
                pila.append(.prop(p))
            case 0x41, 0x6e, 0x6f: pila.append(.int(i.v))
            case 0x42, 0x43:
                let n = min(i.v, pila.count), l = Array(pila.suffix(n)); pila.removeLast(n)
                pila.append(.args(l, i.op == 0x43))
            case 0x44: pila.append(g.literales.indices.contains(i.v / 8) ? g.literales[i.v / 8] : .vacio)
            case 0x45: pila.append(.simbolo(nom(i.v)))
            case 0x48, 0x49: pila.append(globales[nom(i.v)] ?? .vacio)
            case 0x4e, 0x4f: globales[nom(i.v)] = pop()
            case 0x4a: let n = nom(i.v); pila.append(buscarProp(me, n)?.props[n] ?? .vacio)
            case 0x50: let n = nom(i.v), v = pop(); (buscarProp(me, n) ?? me)?.props[n] = v
            case 0x4b: pila.append(a.indices.contains(i.v / 8) ? a[i.v / 8] : .vacio)
            case 0x51: let v = pop(); if a.indices.contains(i.v / 8) { a[i.v / 8] = v }
            case 0x4c: pila.append(loc.indices.contains(i.v / 8) ? loc[i.v / 8] : .vacio)
            case 0x52: let v = pop(); if loc.indices.contains(i.v / 8) { loc[i.v / 8] = v }
            case 0x53: pc = i.destino
            case 0x54: pc = i.destino; j.latido()
            case 0x55: if !pop().cierto { pc = i.destino }
            case 0x56:
                let (l, r) = popArgs()
                guard g.lista.indices.contains(i.v) else { break }
                // Si el primer argumento es un guion u objeto, la llamada va dirigida a él.
                let v: Valor
                switch l.first {
                case .guion?, .objeto?: v = llamar(g.lista[i.v].nombre, l, g)
                default: v = ejecutar(g.lista[i.v], l, me: me)
                }
                if r { pila.append(v) }
            case 0x57, 0x63, 0x67:
                let (l, r) = popArgs(), n = nom(i.v)
                if n == "return" { resultado = l.first ?? .vacio; return resultadoFinal() }
                let v = llamar(n, l, g)
                if r { pila.append(v) }
            case 0x66: let l = popArgs().0; pila.append(j.propGlobal(nom(i.v), l))
            case 0x5c:
                let p = pop().entero
                switch i.v {
                case 6: let s = pop().entero; pila.append(j.contexto.leerSprite(s, p))
                case 7 where p == 34: pila.append(.int(j.ticks - j.inicioTimer))
                default: j.aviso("get \(i.v):\(p) sin implementar"); pila.append(.int(0))
                }
            case 0x5d:
                let p = pop().entero, v = pop()
                switch i.v {
                case 6: let s = pop().entero; j.contexto.ponerSprite(s, p, v)
                case 7: break // exitLock y similares: sin efecto
                case 9, 11:
                    _ = pop(); let q = pop()
                    guard let mm = j.contexto.miembro(q) else { j.aviso("miembro \(q.cadena) inexistente"); break }
                    if p == 17 { mm.colorTexto = v.entero & 255 } else if p == 2 { mm.texto = v.cadena }
                    else { j.aviso("set \(i.v):\(p) sin implementar") }
                default: j.aviso("set \(i.v):\(p) sin implementar")
                }
            case 0x5f:
                let n = nom(i.v); pila.append(n == "stage" ? .escenario : (globales[n] ?? .vacio))
            case 0x60: _ = pop() // randomSeed, cpuHogTicks, windowList: innecesarios
            case 0x61: let o = pop(); pila.append(j.leerProp(o, nom(i.v)))
            case 0x62: let v = pop(), o = pop(); j.ponerProp(o, nom(i.v), v)
            case 0x64: pila.append(pila.count > i.v ? pila[pila.count - 1 - i.v] : .vacio)
            case 0x65: pila.removeLast(min(i.v, pila.count))
            default: j.aviso("opcode \(String(i.op, radix: 16)) sin implementar en \(m.nombre)")
            }
        }
        return resultadoFinal()
    }
    private func resultadoFinal() -> Valor { let r = resultado; resultado = .vacio; return r }

    func llamar(_ n: String, _ l: [Valor], _ g: Guion?) -> Valor {
        switch l.first {
        case .objeto(let o)?: if let m = metodo(o, n) { return ejecutar(m, l, me: o) }
        case .guion(let s)?:
            if let m = s.porNombre[n] {
                let o = Objeto(s); var a = l; a[0] = .objeto(o)
                let r = ejecutar(m, a, me: o)
                if case .vacio = r { return .objeto(o) }
                return r
            }
        default: break
        }
        if let m = g?.porNombre[n], g?.miembro != nil { return ejecutar(m, l) }
        if let m = j.contexto.manejadorGlobal(n) { return ejecutar(m, l) }
        return j.funcion(n, l)
    }
}
