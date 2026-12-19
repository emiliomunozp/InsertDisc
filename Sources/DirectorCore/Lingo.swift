import Foundation

final class ValueList { var v: [Value]; init(_ v: [Value]) { self.v = v } }
final class PropertyList { var k: [Value] = []; var v: [Value] = [] }
final class ScriptObject {
    let script: Script
    var props: [String: Value] = [:]
    init(_ g: Script) { script = g; for p in g.props { props[p] = .empty } }
}

indirect enum Value {
    case empty, int(Int), real(Double), text(String), symbol(String)
    case list(ValueList), prop(PropertyList), object(ScriptObject), script(Script)
    case member(Int, Movie), window(MovieWindow), stage
    case args([Value], Bool)

    var intValue: Int {
        switch self {
        case .int(let i): return i
        case .real(let d): return d.isFinite ? Int(max(-9e15, min(9e15, d))) : 0
        case .text(let s): return Int(s.trimmingCharacters(in: .whitespaces)) ?? Int(Double(s.trimmingCharacters(in: .whitespaces)) ?? 0)
        default: return 0
        }
    }
    var number: Double {
        switch self {
        case .int(let i): return Double(i)
        case .real(let d): return d
        case .text(let s): return Double(s.trimmingCharacters(in: .whitespaces)) ?? 0
        default: return 0
        }
    }
    var isNumber: Bool {
        switch self {
        case .int, .real, .empty: return true
        case .text(let s): return Double(s.trimmingCharacters(in: .whitespaces)) != nil
        default: return false
        }
    }
    var isReal: Bool {
        switch self {
        case .real: return true
        case .text(let s): return Int(s.trimmingCharacters(in: .whitespaces)) == nil
        default: return false
        }
    }
    var isTrue: Bool { number != 0 }
    var string: String {
        switch self {
        case .empty: return ""
        case .int(let i): return String(i)
        case .real(let d): return String(format: "%.4f", d)
        case .text(let s), .symbol(let s): return s
        case .list(let l): return "[" + l.v.map(\.string).joined(separator: ", ") + "]"
        case .prop(let p): return "[" + zip(p.k, p.v).map { "\($0.string): \($1.string)" }.joined(separator: ", ") + "]"
        default: return "<\(self)>"
        }
    }
    static func bool(_ b: Bool) -> Value { .int(b ? 1 : 0) }
    func equals(_ o: Value) -> Bool {
        switch (self, o) {
        case (.symbol(let a), .symbol(let b)): return a.lowercased() == b.lowercased()
        case (.object(let a), .object(let b)): return a === b
        case (.list(let a), .list(let b)): return a.v.count == b.v.count && zip(a.v, b.v).allSatisfy { $0.equals($1) }
        case (.text(let a), .text(let b)): return a.lowercased() == b.lowercased()
        case (.empty, .text(let b)): return b.isEmpty
        case (.text(let a), .empty): return a.isEmpty
        default:
            if isNumber && o.isNumber { return number == o.number }
            return string.lowercased() == o.string.lowercased()
        }
    }
    func isLess(_ o: Value) -> Bool {
        if isNumber && o.isNumber { return number < o.number }
        return string.lowercased() < o.string.lowercased()
    }
}

struct Instruction { let op: UInt8, v: Int, target: Int }

final class Handler {
    let name: String, args: [String], locals: [String]
    var code: [Instruction] = []
    unowned let script: Script
    init(name: String, args: [String], locals: [String], script: Script) {
        self.name = name; self.args = args; self.locals = locals; self.script = script
    }
}

/// A compiled Lingo script ("Lscr" resource).
final class Script {
    let names: [String]
    private(set) var props: [String] = []
    private(set) var literals: [Value] = []
    private(set) var list: [Handler] = []
    private(set) var byName: [String: Handler] = [:]
    let member: Int

    static func readNames(_ c: Bytes) -> [String] {
        var o = c.u16(16), r = [String]()
        for _ in 0..<c.u16(18) { let l = c.u8(o); r.append(c.text(o + 1, l).lowercased()); o += 1 + l }
        return r
    }
    init(_ c: Bytes, names N: [String]) {
        names = N
        member = c.u32(44) & 0xffff
        func nm(_ i: Int) -> String { N.indices.contains(i) ? N[i] : "?\(i)" }
        props = (0..<c.u16(60)).map { nm(c.u16(c.u32(62) + 2 * $0)) }
        let lo = c.u32(80), ld = c.u32(88)
        for i in 0..<c.u16(78) {
            let t = c.u32(lo + 8 * i), o = c.u32(lo + 8 * i + 4)
            switch t {
            case 4: literals.append(.int(Int(Int32(truncatingIfNeeded: o))))
            case 1: literals.append(.text(c.text(ld + o + 4, c.u32(ld + o))))
            default: literals.append(.empty)
            }
        }
        let ho = c.u32(74)
        for i in 0..<c.u16(72) {
            let h = ho + 42 * i, co = c.u32(h + 8), end = co + c.u32(h + 4)
            let m = Handler(name: nm(c.u16(h)), args: (0..<c.u16(h + 12)).map { nm(c.u16(c.u32(h + 14) + 2 * $0)) },
                              locals: (0..<c.u16(h + 18)).map { nm(c.u16(c.u32(h + 20) + 2 * $0)) }, script: self)
            var index: [Int: Int] = [:], raw: [(UInt8, Int, Int)] = []
            var p = co
            while p < end {
                let q = p, b = c.u8(p); p += 1
                var v = 0
                if b >= 0xc0 { v = c.i32(p); p += 4 } else if b >= 0x80 { v = c.u16(p); p += 2 } else if b >= 0x40 { v = c.u8(p); p += 1 }
                let op = UInt8(b < 0x40 ? b : 0x40 + b % 0x40)
                if op == 0x41 || op == 0x6e {
                    if b < 0x80 { v = Int(Int8(truncatingIfNeeded: v)) } else if b < 0xc0 { v = Int(Int16(truncatingIfNeeded: v)) }
                }
                let d = op == 0x53 || op == 0x55 ? q + v : op == 0x54 ? q - v : 0
                index[q] = raw.count; raw.append((op, v, d))
            }
            m.code = raw.map { Instruction(op: $0.0, v: $0.1, target: $0.2 > 0 ? (index[$0.2] ?? raw.count) : 0) }
            list.append(m); byName[m.name] = m
        }
    }
}

/// Lingo bytecode interpreter.
final class Interpreter {
    unowned let player: Player
    var globals: [String: Value] = [:]
    private var depth = 0
    private var result: Value = .empty
    init(_ player: Player) { self.player = player }

    private func findProp(_ me: ScriptObject?, _ n: String) -> ScriptObject? {
        var o = me
        while let x = o {
            if x.props[n] != nil { return x }
            if case .object(let a)? = x.props["ancestor"] { o = a } else { o = nil }
        }
        return nil
    }
    func method(_ o: ScriptObject, _ n: String) -> Handler? {
        var x: ScriptObject? = o
        while let y = x {
            if let m = y.script.byName[n] { return m }
            if case .object(let a)? = y.props["ancestor"] { x = a } else { x = nil }
        }
        return nil
    }

    @discardableResult
    func execute(_ m: Handler, _ argv: [Value], me: ScriptObject? = nil) -> Value {
        guard depth < 200 else { player.warn("too much recursion in \(m.name)"); return .empty }
        depth += 1; defer { depth -= 1 }
        var a = argv; while a.count < m.args.count { a.append(.empty) }
        var loc = [Value](repeating: .empty, count: m.locals.count)
        var stack: [Value] = []
        var contexts: [Movie] = []
        defer { if let c = contexts.first { player.context = c } }
        let g = m.script, N = g.names, encoding = m.code
        func pop() -> Value { stack.popLast() ?? .empty }
        func popArgs() -> ([Value], Bool) { if case .args(let l, let r) = pop() { return (l, r) }; return ([], false) }
        func nameAt(_ i: Int) -> String { N.indices.contains(i) ? N[i] : "" }
        func arith(_ x: Value, _ y: Value, _ fi: (Int, Int) -> Int, _ fd: (Double, Double) -> Double) -> Value {
            if case .list(let l) = x {
                if case .list(let r) = y { return .list(ValueList(zip(l.v, r.v).map { arith($0, $1, fi, fd) })) }
                return .list(ValueList(l.v.map { arith($0, y, fi, fd) }))
            }
            if case .prop(let l) = x {
                let n = PropertyList(); n.k = l.k; n.v = l.v.map { arith($0, y, fi, fd) }; return .prop(n)
            }
            if x.isReal || y.isReal { return .real(fd(x.number, y.number)) }
            return .int(fi(x.intValue, y.intValue))
        }
        var pc = 0
        while pc < encoding.count && !player.stopped {
            let i = encoding[pc]; pc += 1
            switch i.op {
            case 0x01, 0x02: return finalResult()
            case 0x03: stack.append(.int(0))
            case 0x04: let y = pop(), x = pop(); stack.append(arith(x, y, &*, *))
            case 0x05: let y = pop(), x = pop(); stack.append(arith(x, y, &+, +))
            case 0x06: let y = pop(), x = pop(); stack.append(arith(x, y, &-, -))
            case 0x07: let y = pop(), x = pop(); stack.append(arith(x, y, { $1 == 0 ? 0 : $0 / $1 }, { $1 == 0 ? 0 : $0 / $1 }))
            case 0x08: let y = pop(), x = pop(); stack.append(arith(x, y, { $1 == 0 ? 0 : $0 % $1 }, { $1 == 0 ? 0 : fmod($0, $1) }))
            case 0x09: let x = pop(); stack.append(x.isReal ? .real(-x.number) : .int(-x.intValue))
            case 0x0a: let y = pop(), x = pop(); stack.append(.text(x.string + y.string))
            case 0x0b: let y = pop(), x = pop(); stack.append(.text(x.string + " " + y.string))
            case 0x0c: let y = pop(), x = pop(); stack.append(.bool(x.isLess(y)))
            case 0x0d: let y = pop(), x = pop(); stack.append(.bool(x.isLess(y) || x.equals(y)))
            case 0x0e: let y = pop(), x = pop(); stack.append(.bool(!x.equals(y)))
            case 0x0f: let y = pop(), x = pop(); stack.append(.bool(x.equals(y)))
            case 0x10: let y = pop(), x = pop(); stack.append(.bool(y.isLess(x)))
            case 0x11: let y = pop(), x = pop(); stack.append(.bool(y.isLess(x) || x.equals(y)))
            case 0x12: let y = pop(), x = pop(); stack.append(.bool(x.isTrue && y.isTrue))
            case 0x13: let y = pop(), x = pop(); stack.append(.bool(x.isTrue || y.isTrue))
            case 0x14: stack.append(.bool(!pop().isTrue))
            case 0x15: let y = pop(), x = pop(); stack.append(.bool(x.string.lowercased().contains(y.string.lowercased())))
            case 0x16: let y = pop(), x = pop(); stack.append(.bool(x.string.lowercased().hasPrefix(y.string.lowercased())))
            case 0x19, 0x1a:
                let y = pop().intValue, x = pop().intValue
                let c = player.context!
                if let p = c.rectSprite(x), let q = c.rectSprite(y) { stack.append(.bool(i.op == 0x1a ? p.inside(q) : p.intersection(q) != nil)) }
                else { stack.append(.int(0)) }
            case 0x1c:
                contexts.append(player.context)
                switch pop() {
                case .window(let v): if let p = v.movie { player.context = p }
                case .stage: player.context = player.stage
                default: break
                }
            case 0x1d: if let c = contexts.popLast() { player.context = c }
            case 0x1e: stack.append(.list(ValueList(popArgs().0)))
            case 0x1f:
                let l = popArgs().0, p = PropertyList()
                for q in stride(from: 0, to: l.count - 1, by: 2) { p.k.append(l[q]); p.v.append(l[q + 1]) }
                stack.append(.prop(p))
            case 0x41, 0x6e, 0x6f: stack.append(.int(i.v))
            case 0x42, 0x43:
                let n = min(i.v, stack.count), l = Array(stack.suffix(n)); stack.removeLast(n)
                stack.append(.args(l, i.op == 0x43))
            case 0x44: stack.append(g.literals.indices.contains(i.v / 8) ? g.literals[i.v / 8] : .empty)
            case 0x45: stack.append(.symbol(nameAt(i.v)))
            case 0x48, 0x49: stack.append(globals[nameAt(i.v)] ?? .empty)
            case 0x4e, 0x4f: globals[nameAt(i.v)] = pop()
            case 0x4a: let n = nameAt(i.v); stack.append(findProp(me, n)?.props[n] ?? .empty)
            case 0x50: let n = nameAt(i.v), v = pop(); (findProp(me, n) ?? me)?.props[n] = v
            case 0x4b: stack.append(a.indices.contains(i.v / 8) ? a[i.v / 8] : .empty)
            case 0x51: let v = pop(); if a.indices.contains(i.v / 8) { a[i.v / 8] = v }
            case 0x4c: stack.append(loc.indices.contains(i.v / 8) ? loc[i.v / 8] : .empty)
            case 0x52: let v = pop(); if loc.indices.contains(i.v / 8) { loc[i.v / 8] = v }
            case 0x53: pc = i.target
            case 0x54: pc = i.target; player.heartbeat()
            case 0x55: if !pop().isTrue { pc = i.target }
            case 0x56:
                let (l, r) = popArgs()
                guard g.list.indices.contains(i.v) else { break }
                // If the first argument is a script or an object, the call is addressed to it.
                let v: Value
                switch l.first {
                case .script?, .object?: v = call(g.list[i.v].name, l, g)
                default: v = execute(g.list[i.v], l, me: me)
                }
                if r { stack.append(v) }
            case 0x57, 0x63, 0x67:
                let (l, r) = popArgs(), n = nameAt(i.v)
                if n == "return" { result = l.first ?? .empty; return finalResult() }
                let v = call(n, l, g)
                if r { stack.append(v) }
            case 0x66: let l = popArgs().0; stack.append(player.globalProp(nameAt(i.v), l))
            case 0x5c:
                let p = pop().intValue
                switch i.v {
                case 6: let s = pop().intValue; stack.append(player.context.getSprite(s, p))
                case 7 where p == 34: stack.append(.int(player.ticks - player.timerStart))
                default: player.warn("get \(i.v):\(p) not implemented"); stack.append(.int(0))
                }
            case 0x5d:
                let p = pop().intValue, v = pop()
                switch i.v {
                case 6: let s = pop().intValue; player.context.setSprite(s, p, v)
                case 7: break // exitLock and the like: no effect
                case 9, 11:
                    _ = pop(); let q = pop()
                    guard let mm = player.context.member(q) else { player.warn("member \(q.string) not found"); break }
                    if p == 17 { mm.textColor = v.intValue & 255 } else if p == 2 { mm.text = v.string }
                    else { player.warn("set \(i.v):\(p) not implemented") }
                default: player.warn("set \(i.v):\(p) not implemented")
                }
            case 0x5f:
                let n = nameAt(i.v); stack.append(n == "stage" ? .stage : (globals[n] ?? .empty))
            case 0x60: _ = pop() // randomSeed, cpuHogTicks, windowList: not needed
            case 0x61: let o = pop(); stack.append(player.getProp(o, nameAt(i.v)))
            case 0x62: let v = pop(), o = pop(); player.setProp(o, nameAt(i.v), v)
            case 0x64: stack.append(stack.count > i.v ? stack[stack.count - 1 - i.v] : .empty)
            case 0x65: stack.removeLast(min(i.v, stack.count))
            default: player.warn("opcode \(String(i.op, radix: 16)) not implemented in \(m.name)")
            }
        }
        return finalResult()
    }
    private func finalResult() -> Value { let r = result; result = .empty; return r }

    func call(_ n: String, _ l: [Value], _ g: Script?) -> Value {
        switch l.first {
        case .object(let o)?: if let m = method(o, n) { return execute(m, l, me: o) }
        case .script(let s)?:
            if let m = s.byName[n] {
                let o = ScriptObject(s); var a = l; a[0] = .object(o)
                let r = execute(m, a, me: o)
                if case .empty = r { return .object(o) }
                return r
            }
        default: break
        }
        if let m = g?.byName[n], g?.member != nil { return execute(m, l) }
        if let m = player.context.globalHandler(n) { return execute(m, l) }
        return player.function(n, l)
    }
}
