// Windowless test bench: runs a list of commands on a virtual clock.
// usage: TestRunner <folder> <MOVIE> [command ...]
//   t:SEC  wait   c:X,Y  click   b:X,Y  press   m:X,Y  move   s:X,Y  release   k:KEY
//   f:FILE.png  screenshot   d  dump sprites   g:NAME  global   e:LABEL  jump   go:MOVIE   shift:0/1
import Foundation
import DirectorCore

setvbuf(stdout, nil, _IOLBF, 4096)
let a = CommandLine.arguments
var seen = Set<String>()
var screen: ([UInt8], Int, Int) = ([], 0, 0), colors = Colors.mac
guard a.count > 2 else { print("usage: TestRunner <folder> <MOVIE|ALL|WIN|TRACE> [commands]\n       TestRunner <game.exe> OPEN [commands]\n       TestRunner START <file.png>"); exit(2) }
final class NullAudio: AudioOutput {
    func play(_ c: Int, _ s: Sound) { if ProcessInfo.processInfo.environment["VERBOSE"] != nil { print("   ♪\(c) \(s.name) \(String(format: "%.1f", s.duration))s") } }
    func stop(_ c: Int) {}
    func volume(_ c: Int, _ v: Float) {}
}
if a[1] == "START" { screen = (StartScreen.draw(), StartScreen.w, StartScreen.h); savePNG(a[2]); exit(0) }
/// Runs the engine on its own thread and stops it at the given time, even inside a handler: some games never leave theirs.
final class TurnClock: Clock {
    private(set) var now = 0.0
    private var goal = 0.0, running = false
    private let go = DispatchSemaphore(value: 0), reached = DispatchSemaphore(value: 0)
    func sleep(_ s: Double) { now += max(s, 0); while now >= goal { reached.signal(); go.wait() } }
    /// Lets the engine work for some seconds of its time; false if it takes too long.
    func run(_ s: Double, _ start: @escaping () -> Void) -> Bool {
        goal = now + s
        if running { go.signal() } else { running = true; let t = Thread { start(); self.goal = .infinity; self.reached.signal() }; t.stackSize = 8 << 20; t.start() }
        return reached.wait(timeout: .now() + 60) == .success
    }
}
let listOfModes = ["WIN", "TRACE", "AUDIT", "VIDEOS", "BITMAPS", "INKS", "BOXES", "ALL"]
let turns: TurnClock? = a.count > 2 && !listOfModes.contains(a[2]) ? TurnClock() : nil
let clock = VirtualClock(), theClock: Clock = turns ?? clock, nullAudio = NullAudio(), target = URL(fileURLWithPath: a[1])
func makePlayer() -> Player {
    guard a[2] == "OPEN" else { return Player(folder: target, clock: theClock) }
    do { return Player(game: try Game(opening: target), clock: theClock) } catch { print("cannot open: \(explain(error))"); exit(1) }
}
let player = makePlayer()
player.audio = nullAudio
// RESUME=MOVIE:handler,... as in the resume entry of game.json
for x in (ProcessInfo.processInfo.environment["RESUME"] ?? "").split(separator: ",") { let q = x.split(separator: ":"); player.resumable[String(q[0])] = String(q[1]) }
player.onWarning = { print("  ! \($0)") }
player.onMissing = { print("  missing: \(Strings.current.missing.with($0))") }
player.onPresent = { screen = ($0, $1, $2); colors = $3 }
player.onPrint = { _, w, h, _ in print("  print \(w)x\(h)") }

/// 8-bit palette PNG with stored blocks: needs no libraries.
func savePNG(_ path: String) {
    let (p, w, h) = screen
    guard w > 0 else { return }
    func be(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: v >> (24 - 8 * UInt32($0))) } }
    func crc(_ d: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xffff_ffff
        for b in d { c ^= UInt32(b); for _ in 0..<8 { c = c & 1 != 0 ? 0xedb8_8320 ^ c >> 1 : c >> 1 } }
        return ~c
    }
    func chunk(_ t: String, _ d: [UInt8]) -> [UInt8] { let x = Array(t.utf8) + d; return be(UInt32(d.count)) + x + be(crc(x)) }
    var raw = [UInt8](), z: [UInt8] = [0x78, 1]
    for y in 0..<h { raw.append(0); raw += p[(y * w)..<((y + 1) * w)] }
    for i in stride(from: 0, to: raw.count, by: 65535) {
        let n = min(65535, raw.count - i)
        z += [i + n == raw.count ? 1 : 0, UInt8(n & 255), UInt8(n >> 8), UInt8(~n & 255), UInt8(~n >> 8 & 255)] + raw[i..<(i + n)]
    }
    var a: UInt32 = 1, b: UInt32 = 0
    for v in raw { a = (a + UInt32(v)) % 65521; b = (b + a) % 65521 }
    z += be(b << 16 | a)
    let png: [UInt8] = [0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10] + chunk("IHDR", be(UInt32(w)) + be(UInt32(h)) + [8, 3, 0, 0, 0])
        + chunk("PLTE", colors.rgb.flatMap { [$0.0, $0.1, $0.2] }) + chunk("IDAT", z) + chunk("IEND", [])
    try? Data(png).write(to: URL(fileURLWithPath: path))
}
func wait(_ s: Double) {
    if let turns {
        if player.stopped { return }
        if !turns.run(s, { if a[2] == "OPEN" { player.launch() } else { player.load(a[2]) }; player.run() }) { print("HANGS in \(player.movieName) c\(player.currentFrame)"); exit(1) }
        return
    }
    let f = clock.now + s; while clock.now < f && !player.stopped { withPool { player.step() } }
}
func xy(_ s: Substring) -> (Int, Int) { let q = s.split(separator: ",").map { Int($0)! }; return (q[0], q[1]) }

func click(_ p: (Int, Int)) { player.move(p.0, p.1); player.post(.down(p.0, p.1)); wait(0.15); player.post(.up(p.0, p.1)); wait(0.5) }
func drag(_ p: (Int, Int), _ q: (Int, Int)) {
    player.move(p.0, p.1); player.post(.down(p.0, p.1)); wait(0.4)
    for k in 1...5 { player.move(p.0 + (q.0 - p.0) * k / 5, p.1 + (q.1 - p.1) * k / 5); wait(0.15) }
    wait(0.4); player.post(.up(q.0, q.1)); wait(0.5)
}
func n(_ g: String) -> Int { Int(player.global(g)) ?? -1 }
/// Wins a minigame of Ozzie's World with a simulated mouse; returns the outcome.
func win(_ game: String) -> String {
    player.load(game); wait(20)
    switch game.prefix(2) {
    case "PZ":
        for i in 26...41 {
            guard let p = player.clickablePoint(i) else { return "piece \(i) cannot be clicked" }
            drag(p, (((i - 26) % 4 + 1) * 80 + 56, ((i - 26) / 4 + 1) * 80 + 40))
        }
        return n("gCount") == 16 ? "WON" : "placed \(n("gCount"))/16"
    case "HP":
        let initial = n("gClickCount")
        for _ in 0..<3 { for i in 10...25 where player.sprite(i)?.visible == true { if let p = player.clickablePoint(i) { click(p); wait(0.4) } } }
        return n("gClickCount") == 0 ? "WON" : "left \(n("gClickCount")) of \(initial)"
    case "MP":
        let deck = player.global("gDeck").dropFirst().dropLast().split(separator: ",").map { Int($0.split(separator: ":")[1].trimmingCharacters(in: .whitespaces))! }
        for v in 1...12 { for c in [v, v + 12] {
            let i = deck.firstIndex(of: c)! + 10
            if player.sprite(i)?.visible == true, let p = player.clickablePoint(i) { click(p); wait(1) }
        } }
        if n("gPairCount") < 13, let i = deck.firstIndex(of: 25), let p = player.clickablePoint(i + 10) { click(p); wait(1) }
        return n("gPairCount") == 13 ? "WON" : "pairs \(n("gPairCount"))/13"
    case "CT":
        for _ in 0..<150 where n("gCount") < 12 {
            if let i = (19...42).first(where: { if let s = player.sprite($0) { return s.visible && s.x0 < 400 && s.x0 > 60 && s.member >= 9 && s.member <= 20 }; return false }),
               let p = player.clickablePoint(i), let s = player.sprite(i), let b = player.sprite((s.member - 9) / 3 + 1) {
                drag(p, ((b.x0 + b.x1) / 2 + p.0 - (s.x0 + s.x1) / 2, (b.y0 + b.y1) / 2 + p.1 - (s.y0 + s.y1) / 2))
            }
            wait(0.5)
            if player.currentFrame > 5 { break }
        }
        return n("gCount") >= 12 ? "WON" : "sorted \(n("gCount"))/12"
    default: return "?"
    }
}

if a[2] == "WIN" {
    for g in player.movies where ["PZGM", "HPGM", "HPKG", "MPGM", "CTGM"].contains(String(g.prefix(4))) && (a.count < 4 || g.hasPrefix(a[3])) {
        print(g, win(g), "c\(player.currentFrame)")
        if a.count > 4 { savePNG(a[4] + "/" + g.dropLast(4) + ".png") }
    }
} else if a[2] == "TRACE" {
    // Clicks every active area of every scene and notes where it leads.
    for m in ["MAINSTR", "HMMAIN", "BEMAIN", "GRMAIN", "FRMAIN", "VTMAIN"] + player.movies.filter({ "EX,CL,PZ,HP,MP,CT".contains($0.prefix(2)) }).map({ String($0.dropLast(4)) }) {
        let label = m == "MAINSTR" ? "MAP" : nil
        for shift in m.hasSuffix("MAIN") ? [false, true] : [false] {
            var targets: [String] = []
            for i in 1...48 {
                player.modifiers(shift: shift, option: false)
                player.load(m); if let e = label { player.goTo(e) }; wait(1.5)
                guard let p = player.clickablePoint(i) else { continue }
                let c0 = player.currentFrame
                click(p); wait(1)
                let end = player.movieName.dropLast(4) + (player.stopped ? " END" : "")
                if end != m { targets.append("\(i)→\(end)") } else if abs(player.currentFrame - c0) > 8 { targets.append("\(i):c\(player.currentFrame)") }
            }
            print(m, shift ? "(shift)" : "", targets.joined(separator: " "))
        }
    }
} else if a[2] == "AUDIT" {
    // AUDIT <dir> <shard/of> [seconds]: plays every movie clicking around, and saves the frame of each with most pure magenta.
    let q = a[4].split(separator: "/").map { Int($0)! }, limit = Date().addingTimeInterval(95), secs = a.count > 5 ? Double(a[5])! : 40
    var worst = 0, notes = "", was: (([UInt8], Int, Int), Colors)?
    player.onPresent = { b, w, h, c in
        screen = (b, w, h); colors = c
        for x in player.whiteBoxes where seen.insert(player.movieName + x.prefix { $0 != "[" }).inserted {
            print("BOX \(player.movieName) c\(player.currentFrame) \(x)"); savePNG("\(a[3])/box-\(player.movieName.dropLast(4))-\(seen.count).png")
        }
        let bad = c.rgb.map { $0.0 > 200 && $0.1 < 80 && $0.2 > 200 }
        let n = b.reduce(0) { $0 + (bad[Int($1)] ? 1 : 0) }
        if n > worst { worst = n; was = (screen, c); notes = "c\(player.currentFrame) \(String(format: "%.1f", clock.now))s\n" + player.dump }
    }
    var random = SystemRandomNumberGenerator()
    for (i, n) in player.movies.enumerated() where i % q[1] == q[0] {
        worst = 0; was = nil; player.load(n)
        let end = clock.now + secs
        wait(5)
        while clock.now < end && !player.stopped && Date() < limit {
            if !n.hasPrefix(player.movieName.uppercased()) { player.goTo(movie: String(n.dropLast(4))); wait(2) }
            if let p = (1...48).compactMap({ player.clickablePoint($0) }).randomElement(using: &random) { player.move(p.0, p.1); player.post(.down(p.0, p.1)); clock.alarm = (clock.now + 0.12, { player.post(.up(p.0, p.1)) }); wait(0.5) }
            wait(1.5)
        }
        print("\(worst) \(n)")
        if let x = was, worst > 60 { screen = x.0; colors = x.1; let f = a[3] + "/" + n.dropLast(4); savePNG(f + ".png"); try? notes.write(toFile: f + ".txt", atomically: true, encoding: .utf8) }
    }
} else if a[2] == "VIDEOS" {
    // VIDEOS <file>: writes there the pictures of each video, and waits for a line before going on.
    player.eachVideo { u, w, h, long, sound, d in
        try? Data(d).write(to: URL(fileURLWithPath: a[3]))
        print("\(u.path)\t\(w)\t\(h)\t\(long)\t\(sound)"); _ = readLine()
    }
} else if a[2] == "BITMAPS" {
    for n in player.movies { player.load(n); for b in player.bitmaps { print("\(n)\t\(b)") } }
} else if a[2] == "INKS" {
    for n in player.movies { player.load(n); for (k, f) in player.inkUses { print("\(n) \(k) \(f)") } }
} else if a[2] == "BOXES" {
    // BOXES <dir> <shard/of>: shows every frame of every movie, without its scripts moving on, and reports white boxes.
    let q = a[4].split(separator: "/").map { Int($0)! }
    var i = -1
    for n in player.movies {
        player.load(n); let total = player.frameCount, have = player.movieName
        for f in 1...max(1, total) {
            i += 1; if i / 50 % q[1] != q[0] { continue }
            if player.movieName != have { player.load(n) }
            player.show(frame: f)
            for w in player.whiteBoxes {
                let key = n + " " + w.prefix { $0 != "[" }
                if !seen.insert(key).inserted { continue }
                print("\(n) f\(f) \(w)"); savePNG("\(a[3])/\(n.dropLast(4))-\(f).png")
            }
        }
    }
} else if a[2] == "ALL" {
    // Loads and runs every movie for a few seconds to detect failures.
    for n in player.movies {
        player.load(n); wait(6)
        print(n, "→", player.movieName, "c\(player.currentFrame)")
        if a.count > 3 { savePNG(a[3] + "/" + n.dropLast(4) + ".png") }
    }
} else {
    wait(0.001)
    for o in a.dropFirst(3) {
        let p = o.split(separator: ":", maxSplits: 1), v = p.count > 1 ? p[1] : ""
        switch p[0] {
        case "t": wait(Double(v)!)
        case "c": let (x, y) = xy(v); player.move(x, y); player.post(.down(x, y)); wait(0.12); player.post(.up(x, y)); wait(0.12)
        case "n":   // click a sprite
            guard let (x, y) = player.clickablePoint(Int(v)!) else { print("  sprite \(v) cannot be clicked"); break }
            player.move(x, y); player.post(.down(x, y)); wait(0.12); player.post(.up(x, y)); wait(0.12)
        case "b": let (x, y) = xy(v); player.post(.down(x, y)); wait(0.12)
        case "m": let (x, y) = xy(v); player.move(x, y); wait(0.15)
        case "s": let (x, y) = xy(v); player.post(.up(x, y)); wait(0.12)
        case "k": player.post(.key(v == "space" ? " " : String(v))); wait(0.1)
        case "f": savePNG(String(v))
        case "d": print(player.dump)
        case "g": print("  \(v) =", player.global(String(v)))
        case "fr": player.goTo(frame: Int(v)!); wait(0.1)
        case "e": player.goTo(String(v)); wait(0.1)
        case "go": player.goTo(movie: String(v)); wait(0.1)
        case "monkey":
            // monkey:MOVIE,CLICKS  random clicks on whatever reacts; goes back to the movie when it leaves it
            let q = v.split(separator: ","), m = String(q[0])
            player.goTo(movie: m); wait(3)
            var visited = Set<Int>()
            for _ in 0..<(Int(q[1]) ?? 50) {
                if player.stopped { print("  END"); break }
                if !m.uppercased().hasSuffix(player.movieName.uppercased()) { player.goTo(movie: m); wait(3) }
                visited.insert(player.currentFrame)
                let options = (1...48).compactMap { player.clickablePoint($0) }
                let (x, y) = (Bool.random() ? options.randomElement() : nil) ?? (Int.random(in: 0..<640), Int.random(in: 0..<480))
                player.move(x, y); player.post(.down(x, y)); wait(0.12); player.post(.up(x, y)); wait(Double.random(in: 0.3...4))
            }
            print("  frames seen:", visited.sorted())
            let all = player.labels.filter { !$0.name.isEmpty }.map(\.frame).sorted()
            print("  labels seen: \(Set(visited.map { f in all.last { $0 <= f } ?? 0 }).count) of \(all.count)")
        case "labels":
            // labels:HOME,i/n[,dir]  plays every labelled piece of the movie and checks that it comes back to HOME
            let q = v.split(separator: ","), shots = q.count > 2 ? q[2] : nil, home = String(q[0]), share = q[1].split(separator: "/").map { Int($0)! }, m = player.movieName
            player.ignoresQuit = true
            let all = player.labels.filter { !$0.name.isEmpty }.sorted { $0.frame < $1.frame }
            func at() -> String { player.movieName == m ? all.last { $0.frame <= player.currentFrame }?.name ?? "?" : player.movieName }
            for (k, l) in all.enumerated() where k % share[1] == share[0] && l.name != home {
                player.quiet(); player.goTo(frame: l.frame); wait(0.2)
                var spent = 0.2, film = "", moved = false
                while at() != home, player.movieName == m, spent < 45, !(l.name.contains("Prompt") && spent > 12), !(l.name.contains("YesNo") && at().contains("YesNo") && spent > 5) {
                    wait(0.5); spent += 0.5
                    for p in player.playing where film != String(p.split(separator: " ")[0]) { film = String(p.split(separator: " ")[0]); print("  \(l.name) video \(p)") }
                    if player.playing.contains(where: { $0.hasSuffix("▶") }), !moved, spent > 1.5 { moved = true; if let shots { savePNG("\(shots)/video-\(m)-\(l.name).png") } }
                    for x in player.whiteBoxes where seen.insert(x.prefix { $0 != "[" } + "").inserted { print("  BOX c\(player.currentFrame) \(x)"); if let shots { savePNG("\(shots)/box-\(m)-\(player.currentFrame).png") } }
                }
                if spent >= 45 || player.movieName != m { print("  \(l.name) → \(at()) c\(player.currentFrame) \(Int(spent))s \(player.playing)") }
                if player.movieName != m || player.global("gBackArray").isEmpty || player.global("gIdiom").isEmpty {
                    player.goTo(movie: m); player.post(.down(5, 5)); wait(0.5); player.post(.up(5, 5)); wait(7)
                    if player.movieName != m { player.goTo(movie: m); wait(8) }
                }
            }
        case "save": player.save { try? $0?.write(to: URL(fileURLWithPath: String(v))); print("  saved \($0?.count ?? 0)") }; wait(0.1)
        case "load": player.load(saved: try! Data(contentsOf: URL(fileURLWithPath: String(v)))) { print("  loaded \($0)") }; wait(0.1)
        case "shift": player.modifiers(shift: v == "1", option: false)
        default: print("unknown command", o)
        }
        print("\(o)  [\(String(format: "%.1f", theClock.now))s \(player.movieName) c\(player.currentFrame)\(player.stopped ? " END" : "")]")
    }
}
for (k, n) in player.warnings.sorted(by: { $0.value > $1.value }) { print("warning ×\(n): \(k)") }
