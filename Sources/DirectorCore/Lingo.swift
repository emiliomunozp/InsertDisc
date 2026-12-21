import Foundation

final class ValueList { var v: [Value]; var sorted = false; init(_ v: [Value]) { self.v = v } }
final class PropertyList {
    var k: [Value] = [], v: [Value] = [], sorted = false
    /// Once sorted, a list stays in order.
    func add(_ a: Value, _ b: Value) { let i = sorted ? k.firstIndex { a.isLess($0) } ?? k.count : k.count; k.insert(a, at: i); v.insert(b, at: i) }
    func sort() { let o = k.indices.sorted { k[$0].isLess(k[$1]) || !k[$1].isLess(k[$0]) && $0 < $1 }; k = o.map { k[$0] }; v = o.map { v[$0] }; sorted = true }
}
final class ScriptObject {
    let script: Script
    var props: [String: Value] = [:]
    init(_ g: Script) { script = g; for p in g.props { props[p] = .empty } }
}

indirect enum Value {
    case empty, int(Int), real(Double), text(String), symbol(String)
    case list(ValueList), prop(PropertyList), object(ScriptObject), script(Script)
    case member(Int, Movie), window(MovieWindow), stage, file(TextFile)
    case args([Value], Bool)

    var intValue: Int {
        switch self {
        case .int(let i): return i
        case .real(let d): return d.isFinite ? Int(max(-9e15, min(9e15, d))) : 0
        case .member(let n, _): return n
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
    let d4: Bool      // Director 4: smaller records and no cast libraries
    private(set) var factory: String?   // Director 4: name of the kind of object it describes, if it does
    var source = ""   // movie it belongs to

    static func readNames(_ c: Bytes) -> [String] {
        var o = c.u16(16), r = [String]()
        for _ in 0..<c.u16(18) { let l = c.u8(o); r.append(c.text(o + 1, l).lowercased()); o += 1 + l }
        return r
    }
    init(_ c: Bytes, names N: [String], member n4: Int? = nil) {
        names = N; d4 = n4 != nil
        member = n4 ?? c.u32(44) & 0xffff
        func nm(_ i: Int) -> String { N.indices.contains(i) ? N[i] : "?\(i)" }
        if n4 != nil, c.u16(40) & 0x10 != 0, c.u16(48) != 0xffff { factory = nm(c.u16(48)) }
        props = (0..<c.u16(60)).map { nm(c.u16(c.u32(62) + 2 * $0)) }
        let lo = c.u32(80), ld = c.u32(88)
        for i in 0..<c.u16(78) {
            let t = d4 ? c.u16(lo + 6 * i) : c.u32(lo + 8 * i), o = c.u32(d4 ? lo + 6 * i + 2 : lo + 8 * i + 4)
            switch t {
            case 4: literals.append(.int(Int(Int32(truncatingIfNeeded: o))))
            case 9:
                // 80-bit floating point number.
                let q = ld + o + 4, m = Double(c.u32(q + 2)) * 4294967296 + Double(c.u32(q + 6))
                literals.append(.real((c.u16(q) & 0x8000 != 0 ? -1 : 1) * m * pow(2, Double((c.u16(q) & 0x7fff) - 16383 - 63))))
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
    private(set) var running: [String] = []   // the handlers that are being executed
    private var result: Value = .empty
    var delimiter: Character = ","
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
        depth += 1; running.append(m.name); defer { depth -= 1; running.removeLast() }
        var a = argv; while a.count < m.args.count { a.append(.empty) }
        var loc = [Value](repeating: .empty, count: m.locals.count)
        var stack: [Value] = []
        var contexts: [Movie] = []
        defer { if let c = contexts.first { player.context = c } }
        let g = m.script, N = g.names, encoding = m.code, unit = g.d4 ? 6 : 8
        func pop() -> Value { stack.popLast() ?? .empty }
        func popArgs() -> ([Value], Bool) { if case .args(let l, let r) = pop() { return (l, r) }; return ([], false) }
        func popChunk() -> [Int] { let n = min(8, stack.count), l = stack.suffix(n).map(\.intValue); stack.removeLast(n); return l }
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
        while pc < encoding.count && !player.interrupted {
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
            case 0x17: let s = pop().string; stack.append(.text(Chunk.read(s, Chunk(popChunk()), delimiter)))
            case 0x18: let s = pop().string; stack.append(.text(Chunk.write(s, Chunk(popChunk()), "", 1, delimiter)))
            case 0x1b: if !g.d4 { _ = pop() }
                let q = pop()
                if let mm = player.context.member(q) { stack.append(.text(mm.text)) } else { player.warn("field \(q.string) not found"); stack.append(.empty) }
            case 0x59, 0x5a:
                // put … into/after/before a variable or a field, or a piece of it.
                let target: Value, read: String, kind = i.v & 15
                var write: (String) -> Void = { _ in }
                if kind == 6 || kind == 1 || kind == 2 || kind == 3 || kind == 4 || kind == 5 { target = pop() } else { target = .empty }
                switch kind {
                case 4: let k = target.intValue / unit; read = a.indices.contains(k) ? a[k].string : ""; write = { if a.indices.contains(k) { a[k] = .text($0) } }
                case 5: let k = target.intValue / unit; read = loc.indices.contains(k) ? loc[k].string : ""; write = { if loc.indices.contains(k) { loc[k] = .text($0) } }
                case 6: let mm = player.context.member(target); read = mm?.text ?? ""; write = { mm?.text = $0 }
                default: let k = target.string.lowercased(); read = globals[k]?.string ?? ""; write = { [self] in globals[k] = .text($0) }
                }
                let piece = i.op == 0x5a ? Chunk(popChunk()) : nil, new = pop().string
                write(Chunk.write(read, piece, new, i.v >> 4, delimiter))
            case 0x46: stack.append(.symbol(nameAt(i.v)))
            case 0x58:
                // Call whose first argument is the name of a variable.
                let subject = pop(), n = i.v == 1 ? subject.string.lowercased() : ""
                var (l, r) = popArgs()
                // Objects of Director 4: name(mMessage, …), where the name can be a kind of object or whatever holds one.
                if case .symbol(let s)? = l.first {
                    let o: Value
                    switch i.v {
                    case 3: o = me.map { .object($0) } ?? .empty
                    case 4: let k = subject.intValue / unit; o = a.indices.contains(k) ? a[k] : .empty
                    case 5: let k = subject.intValue / unit; o = loc.indices.contains(k) ? loc[k] : .empty
                    default: o = s.lowercased() == "mnew" ? player.context.factory(n).map { .script($0) } ?? .empty : globals[n] ?? findProp(me, n)?.props[n] ?? .empty
                    }
                    var target: ScriptObject?
                    if case .object(let x) = o, x.script.factory != nil { target = x } else if case .script(let g) = o { target = ScriptObject(g) }
                    if let x = target {
                        let v = tell(x, s.lowercased(), Array(l.dropFirst()))
                        if r { stack.append(s.lowercased() == "mnew" ? .object(x) : v) }
                        break
                    }
                }
                if n == "return" { result = l.first ?? .empty; return finalResult() }
                let variable = { (k: String) -> Value in
                    if let q = m.locals.firstIndex(of: k) { return loc[q] }
                    if let q = m.args.firstIndex(of: k) { return a[q] }
                    return self.globals[k] ?? .empty
                }
                if case .symbol(let s)? = l.first {
                    let k = s.lowercased()
                    // Old style objects: object(mMessage, …). Only the FileIO extension is known.
                    if k.hasPrefix("m"), n == "fileio" || g.byName[n] == nil && ["mnew", "mdispose"].contains(k) || { if case .file = variable(n) { return true }; return false }() {
                        let v: Value
                        if k == "mnew" { v = l.count > 2 && l[1].string.lowercased() == "read" ? player.textFile(l[2].string).map { .file($0) } ?? .int(-43) : .int(-43) }
                        else if case .file(let f) = variable(n) { v = f.message(k, Array(l.dropFirst())) } else { v = .empty }
                        if r { stack.append(v) }
                        break
                    }
                    l[0] = variable(k)
                }
                let v = call(n, l, g)
                if r { stack.append(v) }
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
            case 0x44: stack.append(g.literals.indices.contains(i.v / unit) ? g.literals[i.v / unit] : .empty)
            case 0x45: stack.append(.symbol(nameAt(i.v)))
            case 0x48, 0x49: stack.append(globals[nameAt(i.v)] ?? .empty)
            case 0x4e, 0x4f: globals[nameAt(i.v)] = pop()
            case 0x4a: let n = nameAt(i.v); stack.append(findProp(me, n)?.props[n] ?? .empty)
            case 0x50: let n = nameAt(i.v), v = pop(); (findProp(me, n) ?? me)?.props[n] = v
            case 0x4b: stack.append(a.indices.contains(i.v / unit) ? a[i.v / unit] : .empty)
            case 0x51: let v = pop(); if a.indices.contains(i.v / unit) { a[i.v / unit] = v }
            case 0x4c: stack.append(loc.indices.contains(i.v / unit) ? loc[i.v / unit] : .empty)
            case 0x52: let v = pop(); if loc.indices.contains(i.v / unit) { loc[i.v / unit] = v }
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
                case 4 where p == 1: let c = pop().intValue; stack.append(.int(player.sounds.indices.contains(c) ? player.sounds[c].level : 0))
                case 7 where p == 26: stack.append(.int(7))   // the loudness of the machine
                case 8 where p == 2: stack.append(.int(player.context.cast.keys.max() ?? 0))
                case 13 where p == 13:
                    let q = pop(), mm = player.context.member(q)
                    stack.append(.int(mm.flatMap { player.context.videoFile($0) }.map { Int($0.duration * 60) } ?? 0))
                case 7 where p == 34: stack.append(.int(player.ticks - player.timerStart))
                case 1 where (1...4).contains(p): stack.append(.int(Chunk.pieces(pop().string, p, delimiter).count))   // the number of chars, words, items, lines
                case 0 where p > 0x0b && p <= 0x0f: stack.append(.text(Chunk.pieces(pop().string, p - 0x0b, delimiter).last.map { String($0) } ?? ""))   // the last …
                case 9, 11:
                    if !g.d4 { _ = pop() }
                    let q = pop(), mm = player.context.member(q)
                    switch p {
                    case 1: stack.append(.text(mm?.name ?? ""))
                    case 2: stack.append(.text(mm?.text ?? ""))
                    case 10: stack.append(.int(mm?.num ?? -1))
                    default: player.warn("get \(i.v):\(p) not implemented"); stack.append(.int(0))
                    }
                default: player.warn("get \(i.v):\(p) not implemented"); stack.append(.int(0))
                }
            case 0x5d:
                let p = pop().intValue, v = pop()
                switch i.v {
                case 6: let s = pop().intValue; player.context.setSprite(s, p, v)
                case 4: let c = pop().intValue; if p == 1 { player.setLevel(c, v.intValue) }
                case 13: _ = pop()   // options of a video that only the authors used
                case 7: break // exitLock and the like: no effect
                case 9, 11:
                    if !g.d4 { _ = pop() }
                    let q = pop()
                    guard let mm = player.context.member(q) else { player.warn("member \(q.string) not found"); break }
                    if p == 17 { mm.textColor = v.intValue & 255 } else if p == 2 { mm.text = v.string }
                    else if i.v == 11, p == 6 { mm.alignment = ["center": 1, "right": -1][v.string.lowercased()] ?? 0 }
                    else if i.v == 11 { }   // font, size and line height: they say again what the member has
                    else if p == 1 { }   // renaming a member: no game looks it up afterwards
                    else { player.warn("set \(i.v):\(p) not implemented") }
                default: player.warn("set \(i.v):\(p) not implemented")
                }
            case 0x5f:
                let n = nameAt(i.v)
                switch n {
                case "stage": stack.append(.stage)
                case "moviename": stack.append(.text(player.context.name))
                case "lastframe": stack.append(.int(player.context.score.frames.count))
                default: stack.append(globals[n] ?? .empty)
                }
            case 0x60: let v = pop(); if nameAt(i.v) == "itemdelimiter" { delimiter = v.string.first ?? "," } // randomSeed, cpuHogTicks, windowList: not needed
            case 0x61: let o = pop(); stack.append(player.getProp(o, nameAt(i.v)))
            case 0x62: let v = pop(), o = pop(); player.setProp(o, nameAt(i.v), v)
            case 0x64: stack.append(stack.count > i.v ? stack[stack.count - 1 - i.v] : .empty)
            case 0x65: stack.removeLast(min(i.v, stack.count))
            default: player.warn("opcode \(String(i.op, radix: 16)) not implemented in \(m.name)")
            }
        }
        return finalResult()
    }
    /// A message for an object of Director 4: what its kind says, or being an array, as they all are.
    private func tell(_ o: ScriptObject, _ n: String, _ a: [Value]) -> Value {
        if let m = method(o, n) { return execute(m, [.object(o)] + a, me: o) }
        switch n {
        case "mput": if a.count > 1 { o.props["#\(a[0].intValue)"] = a[1] }
        case "mget": return o.props["#\(a.first?.intValue ?? 0)"] ?? .empty
        case "mdispose": o.props = ["#gone": .int(1)]   // objectP no longer counts it
        case "mnew": break
        default: player.warn("message “\(n)” not understood")
        }
        return .empty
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

/// What the FileIO extension returns when it opens a file to read it.
final class TextFile {
    private let d: [UInt8]
    private var p = 0
    init(_ d: [UInt8]) { self.d = d }
    func message(_ n: String, _ a: [Value]) -> Value {
        func take(until stop: (UInt8) -> Bool) -> Value {
            let i = p
            while p < d.count { p += 1; if stop(d[p - 1]) { break } }
            return .text(String(d[i..<p].map { Character(UnicodeScalar($0)) }))
        }
        switch n {
        case "mgetlength": return .int(d.count)
        case "mgetposition": return .int(p)
        case "msetposition": p = max(0, min(d.count, a.first?.intValue ?? 0)); return .int(0)
        case "mreadline": return take { $0 == 13 }
        case "mreadword": return take { $0 <= 32 }
        case "mreadchar": return take { _ in true }
        case "mreadfile": return take { _ in false }
        default: return .int(0)
        }
    }
}

/// Part of a text: "char 2 to 3 of word 1 of item 4 of line 2 of …". A 0 means that level is not used.
struct Chunk {
    let levels: [(kind: Int, from: Int, to: Int)]
    /// In the order of the bytecode: first and last char, word, item and line.
    init(_ n: [Int]) {
        guard n.count == 8 else { levels = []; return }
        levels = [4, 3, 2, 1].compactMap { k in let f = n[2 * k - 2], t = n[2 * k - 1]; return f == 0 ? nil : (k, f, t == 0 ? f : t) }
    }
    static func pieces(_ s: Substring, _ kind: Int, _ d: Character) -> [Substring] {
        switch kind {
        case 1: return s.indices.map { s[$0...$0] }
        case 2: return s.split { " \t\n\r".contains($0) }
        case 3: return s.isEmpty ? [] : s.split(separator: d, omittingEmptySubsequences: false)
        default: return s.isEmpty ? [] : s.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r" }
        }
    }
    static func pieces(_ s: String, _ kind: Int, _ d: Character) -> [Substring] { pieces(s[...], kind, d) }
    private func find(_ s: String, _ d: Character) -> Range<String.Index>? {
        var r = s[...]
        for l in levels {
            let p = Chunk.pieces(r, l.kind, d)
            guard l.from >= 1, l.from <= p.count, l.to >= l.from else { return nil }
            r = s[p[l.from - 1].startIndex..<p[min(l.to, p.count) - 1].endIndex]
        }
        return r.startIndex..<r.endIndex
    }
    static func read(_ s: String, _ c: Chunk, _ d: Character) -> String { c.find(s, d).map { String(s[$0]) } ?? "" }
    /// how: 1 into, 2 after, 3 before.
    static func write(_ s: String, _ c: Chunk?, _ new: String, _ how: Int, _ d: Character) -> String {
        guard let c, !c.levels.isEmpty else { return how == 1 ? new : how == 2 ? s + new : new + s }
        var s = s
        // Writing beyond the end adds the items or lines that are missing.
        if c.levels.count == 1, let l = c.levels.first, l.kind > 2 {
            let n = pieces(s, l.kind, d).count
            if l.from > max(n, 1) { s += String(repeating: l.kind == 3 ? d : "\n", count: l.from - max(n, 1)) }
            if n == 0, l.from == 1 { return new }
        }
        guard let r = c.find(s, d) else { return how == 3 ? new + s : s + new }
        switch how {
        case 1: s.replaceSubrange(r, with: new)
        case 2: s.insert(contentsOf: new, at: r.upperBound)
        default: s.insert(contentsOf: new, at: r.lowerBound)
        }
        return s
    }
}

/// "value": numbers, texts, symbols, lists and points written as text.
struct ValueReader {
    private var c: [Character], p = 0
    static func read(_ s: String) -> Value? {
        var r = ValueReader(c: Array(s))
        guard let v = r.item() else { return nil }
        r.spaces(); return r.p == r.c.count ? v : nil
    }
    private init(c: [Character]) { self.c = c }
    private mutating func spaces() { while p < c.count, c[p].isWhitespace { p += 1 } }
    private mutating func eat(_ x: Character) -> Bool { spaces(); if p < c.count, c[p] == x { p += 1; return true }; return false }
    private mutating func word() -> String { let i = p; while p < c.count, c[p].isLetter || c[p].isNumber || c[p] == "_" { p += 1 }; return String(c[i..<p]) }
    private mutating func items(until end: Character) -> [Value]? {
        var l: [Value] = []
        if eat(end) { return l }
        while let v = item() { l.append(v); if eat(end) { return l }; if !eat(",") { return nil } }
        return nil
    }
    private mutating func item() -> Value? {
        spaces()
        guard p < c.count else { return nil }
        if eat("[") { return items(until: "]").map { .list(ValueList($0)) } }
        if eat("#") { return .symbol(word()) }
        if eat("\"") { let i = p; while p < c.count, c[p] != "\"" { p += 1 }; let s = String(c[i..<p]); return eat("\"") ? .text(s) : nil }
        if c[p].isLetter { let n = word().lowercased(); guard ["point", "rect"].contains(n), eat("(") else { return nil }; return items(until: ")").map { .list(ValueList($0)) } }
        let i = p
        while p < c.count, c[p].isNumber || "+-.".contains(c[p]) { p += 1 }
        let s = String(c[i..<p])
        return Int(s).map { .int($0) } ?? Double(s).map { .real($0) }
    }
}
