import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) { if !ok { failures += 1; print("FAIL line \(line): \(what)") } }

/// Drives the engine on a fake clock against a fake tablet.
struct Rig {
    var e = Engine(), t = 100.0, sent: [Report] = [], radio = true
    var edge = Edge.right
    static let main = CGRect(x: 0, y: 0, width: 2560, height: 1440), size = Layout.tile(width: 3504, height: 2190)
    /// The tablet centred on one side of the display.
    static func beside(_ e: Edge) -> CGRect {
        let (w, h) = (size.width, size.height)
        return switch e { case .right: CGRect(x: 2560, y: (1440 - h) / 2, width: w, height: h); case .left: CGRect(x: -w, y: (1440 - h) / 2, width: w, height: h)
            case .bottom: CGRect(x: (2560 - w) / 2, y: 1440, width: w, height: h); case .top: CGRect(x: (2560 - w) / 2, y: -h, width: w, height: h) }
    }
    init(_ edge: Edge = .right, tile: CGRect? = nil, displays: [CGRect] = [Rig.main]) { self.edge = edge; e.arrange(tile: tile ?? Rig.beside(edge), displays: displays); e.available = true }
    mutating func wait(_ s: Double) { for _ in 0..<max(1, Int((s / 0.01).rounded())) { t += 0.01; pump() } }
    mutating func pump() { let ok = radio; var out: [Report] = []; e.pump(at: t) { if ok { out.append($0) }; return ok }; sent += out }
    @discardableResult mutating func move(_ dx: Double, _ dy: Double, x: Double = 2559, y: Double = 720, drag: Bool = false) -> Bool { let s = e.handle(.motion(dx: dx, dy: dy, x: x, y: y, dragging: drag), at: t); wait(0.01); return s }
    @discardableResult mutating func key(_ u: UInt8, _ d: Bool, again: Bool = false) -> Bool { let s = e.handle(.key(u, down: d, repeated: again), at: t); wait(0.01); return s }
    @discardableResult mutating func button(_ i: Int, _ d: Bool) -> Bool { let s = e.handle(.button(i, down: d), at: t); wait(0.01); return s }
    /// Push against the display edge at a point given as a fraction along the tablet.
    mutating func enter(_ f: Double = 0.5, drag: Bool = false, times: Int = 5) {
        let t = e.tile, x = [Edge.left: 0, .right: 2559.5][edge] ?? t.minX + f * t.width, y = [Edge.top: 0, .bottom: 1439.5][edge] ?? t.minY + f * t.height
        let (dx, dy) = [Edge.left: (-10.0, 0.0), .right: (10, 0), .top: (0, -10), .bottom: (0, 10)][edge]!
        for _ in 0..<times { move(dx, dy, x: x, y: y, drag: drag) }; wait(0.45)
    }
    var lastKeys: [UInt8]? { sent.last { $0.id == 1 }?.bytes }
    var lastButtons: UInt8? { sent.last { $0.id == 2 }?.bytes[0] }
    /// Total counts sent, ignoring the corner and the placement.
    func travel(from i: Int) -> (Int, Int) { sent[i...].filter { $0.id == 2 }.reduce((0, 0)) { a, r in (a.0 + Int(Int16(bitPattern: UInt16(r.bytes[1]) | UInt16(r.bytes[2]) << 8)), a.1 + Int(Int16(bitPattern: UInt16(r.bytes[3]) | UInt16(r.bytes[4]) << 8))) } }
}

/// Random sessions written as "input TAB what the engine did", replayed by ../win to prove its copy behaves the same.
func writeTrace(_ path: String) {
    var seed: UInt64 = 7, out = ""
    func rnd(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
    func real(_ a: Double, _ b: Double) -> Double { a + (b - a) * Double(rnd(1_000_000)) / 1_000_000 }
    func f(_ r: CGRect) -> String { "\(r.minX) \(r.minY) \(r.width) \(r.height)" }
    func g(_ v: Double...) -> String { v.map { String(format: "%.3f", $0 == 0 ? 0 : $0) }.joined(separator: " ") }
    let layouts = [[Rig.main], [Rig.main, CGRect(x: 2560, y: 0, width: 1920, height: 1080)], [CGRect(x: -1512, y: 300, width: 1512, height: 982), Rig.main, CGRect(x: 400, y: -1080, width: 1920, height: 1080)]]
    for _ in 0..<400 {
        let ds = layouts[rnd(3)], drop = CGRect(origin: CGPoint(x: real(-4000, 5000), y: real(-3000, 3000)), size: Rig.size), tile = Layout.snap(drop, ds)
        out += "snap \(f(drop)) \(ds.map(f).joined(separator: " "))\t\(g(tile.minX, tile.minY))\n"
        var e = Engine(), t = 100.0; e.arrange(tile: tile, displays: ds); e.available = true
        out += "new \(f(tile)) \(ds.map(f).joined(separator: " "))\t\(e.contacts.map { "\($0.edge.rawValue) " + g($0.lo, $0.hi) }.joined(separator: " "))\n"
        for _ in 0..<150 {
            t += rnd(40) == 0 ? 6 : Double(rnd(40)) / 1000
            var line = "", r = false, sent = ""
            switch rnd(10) {
            case 0, 1, 2:
                let c = e.contacts[rnd(e.contacts.count)], at = real(c.lo - 60, c.hi + 60), p = c.edge.position(in: c.display) - (c.edge == .right || c.edge == .bottom ? 0.5 : 0), m = Double(rnd(60)), o = Double(rnd(9) - 4)
                let (x, y) = c.edge.vertical ? (p, at) : (at, p), s = c.edge == .left || c.edge == .top ? -m : m, (dx, dy) = c.edge.vertical ? (s, o) : (o, s)
                line = "m \(dx) \(dy) \(x) \(y) 0 \(t)"; r = e.handle(.motion(dx: dx, dy: dy, x: x, y: y, dragging: false), at: t)
            case 3, 4: let (dx, dy, g, x) = (real(-300, 300), real(-300, 300), rnd(4) == 0, rnd(2) == 0 ? 1200.0 : 2400.0); line = "m \(dx) \(dy) \(x) 700 \(g ? 1 : 0) \(t)"; r = e.handle(.motion(dx: dx, dy: dy, x: x, y: 700, dragging: g), at: t)
            case 5: let (b, d) = (rnd(3), rnd(2) == 0); line = "b \(b) \(d ? 1 : 0) \(t)"; r = e.handle(.button(b, down: d), at: t)
            case 6: let (k, d, a) = ([UInt8(4), 5, 0xE0, 0xE1, 0xE3, 0xE7][rnd(6)], rnd(2) == 0, rnd(5) == 0); line = "k \(k) \(d ? 1 : 0) \(a ? 1 : 0) \(t)"; r = e.handle(.key(k, down: d, repeated: a), at: t)
            case 7: let (v, h) = (real(-90, 90), real(-90, 90)); line = "s \(v) \(h) \(t)"; r = e.handle(.scroll(v: v, h: h), at: t)
            case 8 where rnd(12) == 0: let on = rnd(3) > 0; line = "a \(on ? 1 : 0)"; e.available = on
            case 8 where rnd(12) == 0: line = "l 0"; e.unlink()
            case 8 where rnd(12) == 0: line = "u 0"; e.unpark()
            default: let ok = rnd(8) > 0; line = "p \(ok ? 1 : 0) \(t)"; e.pump(at: t) { if ok { sent += " \($0.id):" + $0.bytes.map { String(format: "%02x", $0) }.joined() }; return ok }
            }
            let moves = e.takeChanges().map { c -> String in if case let .left(x, y, _) = c { return " L " + g(x, y) }; return " E" }.joined()
            out += "\(line)\t\(r ? 1 : 0) \(e.remote ? 1 : 0)\(moves)\(sent)\n"
        }
    }
    try! out.write(toFile: path, atomically: true, encoding: .utf8)
}

@main struct Tests { static func main() {
    if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--trace" { writeTrace(CommandLine.arguments[2]); exit(0) }
    // Acceleration: the inverse undoes the curve everywhere, and slow motion is the measured 2.04 px/count.
    for p in stride(from: 50.0, through: 30000, by: 250) { let v = Acceleration.counts(pixelsPerSecond: p); check(abs(Acceleration.pixels(countsPerSecond: v) - p) < 0.01 * p, "inverse at \(p) px/s") }
    check(abs(Acceleration.pixels(countsPerSecond: 333) / 333 - 2.0416) < 0.001, "slow gain")

    // The edge does not hold the pointer back: it crosses with the first movement outward, and with no other.
    var r = Rig(); check(!r.move(0, 30) && !r.move(-30, 0) && !r.e.remote, "along the edge or away from it stays"); check(r.move(2, 9) && r.e.remote, "outward crosses at once")
    r = Rig(); for _ in 0..<9 { r.move(50, 0, x: 1200) }; check(!r.e.remote, "mid-screen motion never crosses")
    r = Rig(); r.button(0, true); r.enter(drag: true); check(!r.e.remote, "a drag never crosses"); r.enter(); check(r.e.remote, "a missed release does not block crossing for good")
    r = Rig(); r.e.available = false; r.enter(); check(!r.e.remote, "no crossing while the tablet is away")
    r = Rig(); for _ in 0..<9 { r.move(20, 0, y: 200) }; check(!r.e.remote, "above the tablet the edge stays solid"); for _ in 0..<9 { r.move(20, 0, y: 1210) }; check(!r.e.remote, "below it too"); for _ in 0..<9 { r.move(0, 20, x: 1200, y: 1439.5) }; check(!r.e.remote, "and so do the other edges")

    // Entering: from the corner where it cannot be seen, in one report, to the matching point; and back out at the same point, on every edge.
    let px = { (p: Double) in Int((p / Acceleration.slowGain).rounded()) }, far = -32000
    for (edge, place, back, home) in [
        (Edge.right, (far, px(2190 * 0.25 - 2189)), (-10.0, 0.0), CGPoint(x: 2557, y: Rig.beside(.right).minY + 0.25 * 973)),
        (.left, (px(-7), px(2190 * 0.25 - 2189)), (10, 0), CGPoint(x: 2, y: Rig.beside(.left).minY + 0.25 * 973)),
        (.bottom, (px(3504 * 0.25 - 3503), far), (0, -10), CGPoint(x: Rig.beside(.bottom).minX + 0.25 * 1557, y: 1437)),
        (.top, (px(3504 * 0.25 - 3503), px(-7)), (0, 10), CGPoint(x: Rig.beside(.top).minX + 0.25 * 1557, y: 2))] {
        r = Rig(edge)
        for visit in 1...2 {
            let i = r.sent.count
            r.enter(0.25, times: 1); check(r.e.remote && r.e.takeChanges() == [.entered(edge)], "\(edge): entered")
            let new = r.sent[i...].map { $0 }, want = Report.mouse(0, place.0, place.1)
            check(new == (visit == 1 ? [Engine.corner, want] : [want]), "\(edge), visit \(visit): got \(new) want \(want)")
            r.move(back.0 / 5, back.1 / 5); check(r.e.remote, "\(edge): a trembling hand does not leave"); for _ in 0..<2 { r.move(back.0, back.1) }; check(!r.e.remote, "\(edge): moved back")
            check(r.sent.last == Engine.corner, "\(edge): its pointer is put out of sight")
            if case let .left(x, y, _)? = r.e.takeChanges().last { check(hypot(x - home.x, y - home.y) < 2, "\(edge): back at \(x),\(y), want \(home)") } else { check(false, "left event") }
            r.wait(0.5)
        }
    }
    // The placement goes out at once when the corner was reached long ago; otherwise it waits, and the movement made meanwhile is kept.
    let push = { (r: inout Rig) in while !r.e.remote { r.move(10, 0) } }, away = { (r: inout Rig) in r.e.leave("test", at: r.t); r.wait(0.02) }
    r = Rig(); push(&r); r.wait(0.35); check(r.sent == [Engine.corner], "first visit: nothing but the corner while the radio wakes up"); r.wait(0.1); check(r.sent.count == 2, "then the placement")
    away(&r); r.wait(1); var n = r.sent.count; push(&r); check(r.sent.count == n + 1 && r.sent[n].bytes[1...2] == [0, 0x83], "later visits: placed within the same 10 ms")
    away(&r); n = r.sent.count; push(&r); r.move(4, 0); check(r.sent.count == n, "straight back in: waits, or the tablet would throw the pointer across the screen"); r.wait(0.25); check(r.sent.count == n + 2, "then the placement and the movement")
    // On the way there the radio is woken and the corner is reached in advance, once.
    r = Rig(); r.move(9, 0, x: 1900); r.move(9, 0, x: 2400, y: 100); r.move(-9, 0, x: 2400); check(r.sent.isEmpty, "far away, beside the tablet or leaving: nothing"); for _ in 0..<50 { r.move(1, 0, x: 2400) }; check(r.sent == [Engine.corner], "near the edge: the corner"); push(&r); check(r.sent.count == 2, "and the placement follows at once")
    away(&r); r.wait(6); n = r.sent.count; for _ in 0..<50 { r.move(1, 0, x: 2400) }; check(r.sent[n...] == [Report.mouse(0, 0, 0)], "after a rest: one empty report, which moves nothing"); r.button(0, true); r.wait(6); n = r.sent.count; r.move(1, 0, x: 2400, drag: true); check(r.sent.count == n, "not while dragging")
    for (what, lose) in [("a lost link", { (e: inout Engine) in e.available = false; e.unlink(); e.available = true }), ("a turned tablet", { (e: inout Engine) in e.unpark() })] {
        r = Rig(); r.enter(); away(&r); r.wait(1); lose(&r.e); r.wait(0.1); n = r.sent.count; check(r.e.idle, "\(what): nothing is sent while away"); r.enter(times: 1); check(r.sent[n] == Engine.corner && r.sent.count == n + 2, "\(what): the corner comes first again")
    }
    r = Rig(); r.enter(); r.key(0x04, true); r.radio = false; away(&r); push(&r); r.radio = true; r.wait(0.3); check(r.lastKeys == [0, 0, 0, 0, 0, 0, 0, 0], "a release that was still waiting is not dropped by crossing again")
    // The link takes one report at a time, and the tablet loses what is sent on top of another: leaving is a single report unless something is held.
    r = Rig(); r.enter(); r.key(0x04, true); r.key(0x04, false); r.button(0, true); r.button(0, false); n = r.sent.count; away(&r); check(r.sent[n...] == [Engine.corner], "leaving sends the corner and nothing else")
    r = Rig(); r.enter(); r.key(0x04, true); r.button(0, true); n = r.sent.count; away(&r); check(r.sent.count == n + 3 && r.lastKeys == [0, 0, 0, 0, 0, 0, 0, 0] && r.lastButtons == 0 && r.sent.last == Engine.corner, "what is held is released first")
    r = Rig(); r.enter(); r.key(0x04, true); r.e.unlink(); check(!r.e.remote && r.e.idle, "a lost link leaves nothing to send later")
    r = Rig(); r.key(0x04, true); r.enter(); check(r.key(0x04, true) && r.lastKeys?[2] == 4, "a missed release does not leak the next press to the Mac"); check(r.key(0x04, false) && r.lastKeys?[2] == 0, "and its release goes to the tablet too")

    // Only the touching stretch is a door, but the way back never refuses.
    r = Rig(tile: CGRect(x: 2560, y: 1200, width: 1557, height: 973)); r.enter(0.1); check(r.e.remote && abs(r.e.pad.y - 219) < 2, "hanging below: enters near the tablet's top")
    r.move(50, 400); r.wait(0.1); for _ in 0..<3 { r.move(-60, 0) }; check(!r.e.remote, "returns from below the overlap"); if case let .left(x, y, _)? = r.e.takeChanges().last { check(x == 2557 && y == 1439, "to the nearest touching point: \(x),\(y)") }
    let two = [Rig.main, CGRect(x: 2560, y: 0, width: 1920, height: 1080)]
    r = Rig(.bottom, tile: CGRect(x: 1800, y: 1440, width: 1557, height: 973), displays: two); check(r.e.contacts.count == 1, "below the taller display only"); r.enter(0.2); check(r.e.remote, "crosses from it")
    r = Rig(tile: CGRect(x: 2560, y: 1080, width: 1557, height: 973), displays: two); check(r.e.contacts.map(\.edge) == [.right, .bottom], "in the corner between two displays both sides are doors")
    r.enter(0.1); r.move(500, 0); for _ in 0..<12 { r.move(0, -20) }; check(!r.e.remote, "in through one, out through the other"); if case let .left(x, y, _)? = r.e.takeChanges().last { check(x > 3000 && y == 1077, "onto the second display: \(x),\(y)") }

    // Arranging: whatever is dropped where, the tablet touches a display, overlaps none, and stays put when snapped again.
    let below = Layout.contacts(Rig.beside(.bottom), [Rig.main])[0]   // 502-2059 along the bottom
    check(below.touches(700, 1439.98) && !below.touches(400, 1439.98) && !below.touches(700, 1400), "touches only at its own stretch of the edge")
    let near = Layout.snap(CGRect(x: 2500, y: 245, width: 1557, height: 973), [Rig.main]); check(near == Rig.beside(.right), "dropped near the middle of the right side: \(near)")
    check(Layout.snap(CGRect(x: 2600, y: 20, width: 1557, height: 973), [Rig.main]).minY == 0, "lines up with the top corner"); check(Layout.snap(CGRect(x: 600, y: 1300, width: 1557, height: 973), [Rig.main]).minY == 1440, "below")
    for _ in 0..<20000 {
        var ds = [Rig.main]; if Bool.random() { ds.append(CGRect(x: 2560, y: Double(Int.random(in: -900...1300)), width: 1920, height: 1080)) }; if Bool.random() { ds.append(CGRect(x: -1512, y: Double(Int.random(in: -900...1300)), width: 1512, height: 982)) }
        let t = CGRect(origin: CGPoint(x: Double.random(in: -5000...6000), y: Double.random(in: -4000...4000)), size: Bool.random() ? Rig.size : CGSize(width: Rig.size.height, height: Rig.size.width)), s = Layout.snap(t, ds)
        let ok = !Layout.contacts(s, ds).isEmpty && !ds.contains { $0.intersects(s.insetBy(dx: 0.5, dy: 0.5)) } && s.size == t.size
        check(ok, "dropped at \(t) with \(ds): \(s)"); let again = Layout.snap(s, ds); check(hypot(again.minX - s.minX, again.minY - s.minY) < Layout.magnet, "stays: \(s) → \(again)"); if failures > 5 { break }
    }

    // Motion: swallowed, nothing lost, 2.25 px per point.
    r = Rig(); r.enter(); var i = r.sent.count; for _ in 0..<200 { check(r.move(1, 0.5), "swallowed") }; r.wait(0.05)
    var d = r.travel(from: i); check(abs(Double(d.0) * 2.0416 - 450) < 5 && abs(Double(d.1) * 2.0416 - 225) < 5, "200 pt right → 450 px: \(d)")
    i = r.sent.count; r.radio = false; for _ in 0..<20 { r.move(1, 0) }; r.radio = true; r.wait(0.1); d = r.travel(from: i); check(d.0 > 15 && d.0 < 25, "motion survives a busy radio: \(d)")

    // Returning: only after pushing past the tablet's near edge.
    r = Rig(); r.enter(); r.move(100, 0); r.wait(0.1); r.move(-90, 0); check(r.e.remote, "still inside"); r.move(-50, 0); check(r.e.remote, "at the edge, small push"); r.move(-60, 0); check(!r.e.remote, "pushed back")
    r = Rig(); r.enter(); for _ in 0..<40 { r.move(0, -60) }; check(r.e.remote, "the far edges are walls")
    r = Rig(); r.enter(); r.button(0, true); r.move(-500, 0); check(r.e.remote, "a drag on the tablet does not return"); r.button(0, false)

    // Keys: Command → Ctrl, nothing stuck on either side.
    r = Rig(); r.enter(); check(r.key(0xE3, true) && r.key(0x06, true), "swallowed"); check(r.lastKeys == [1, 0, 6, 0, 0, 0, 0, 0], "Cmd+C sends Ctrl+C"); r.key(0x06, false); r.key(0xE3, false); check(r.lastKeys == [0, 0, 0, 0, 0, 0, 0, 0], "released")
    r = Rig(); check(!r.key(0x04, true), "Mac types locally"); r.enter(); check(!r.key(0x04, true, again: true) && !r.key(0x04, false), "a key held across the edge is released on the Mac"); check(r.key(0x04, true), "the next press goes to the tablet")
    r.e.leave("test", at: r.t); r.wait(0.02); check(r.lastKeys == [0, 0, 0, 0, 0, 0, 0, 0] && r.lastButtons == 0, "leaving releases everything"); check(r.key(0x04, false), "its late release is hidden from the Mac"); check(!r.key(0x04, true), "then the Mac types again"); check(r.e.idle, "idle")
    r = Rig(); r.enter(); for u in UInt8(4)..<12 { r.key(u, true) }; check(r.lastKeys == [0, 0, 4, 5, 6, 7, 8, 9], "six keys at most")

    // Clicks keep their order with motion.
    r = Rig(); r.enter(); i = r.sent.count; _ = r.e.handle(.motion(dx: 5, dy: 0, x: 0, y: 0, dragging: false), at: r.t); _ = r.e.handle(.button(0, down: true), at: r.t); _ = r.e.handle(.button(0, down: false), at: r.t); _ = r.e.handle(.motion(dx: 5, dy: 0, x: 0, y: 0, dragging: false), at: r.t); r.wait(0.05)
    check(r.sent[i...].map { $0.bytes[0] } == [0, 1, 0, 0] && r.sent[i].bytes[1] > 0 && r.sent[i + 3].bytes[1] > 0, "move, press, release, move")

    // Ways out.
    r = Rig(); r.enter(); for _ in 0..<3 { r.key(0xE0, true); r.wait(0.05); r.key(0xE0, false); r.wait(0.05) }; check(!r.e.remote, "three Ctrl taps return")
    r = Rig(); r.enter(); for _ in 0..<3 { r.key(0xE0, true); r.key(0x06, true); r.key(0x06, false); r.key(0xE0, false) }; check(r.e.remote, "Ctrl+C three times does not")
    r = Rig(); r.enter(); r.e.available = false; check(!r.e.remote, "losing the tablet returns")

    // Scrolling keeps fractions; other gestures never reach the Mac while on the tablet.
    r = Rig(); r.enter(); i = r.sent.count; for _ in 0..<10 { _ = r.e.handle(.scroll(v: -10, h: 0), at: r.t); r.wait(0.01) }; check(r.sent[i...].reduce(0) { $0 + Int(Int8(bitPattern: $1.bytes[5])) } == -2, "100 points = 2 notches down"); check(r.e.handle(.other, at: r.t), "gesture hidden")

    // Random input: whatever happens, after leaving nothing is held on the tablet and the Mac sees matching presses and releases.
    var rng = SystemRandomNumberGenerator()
    for _ in 0..<3000 {
        var r = Rig(Edge.allCases.randomElement()!), held = Set<UInt8>(), mac = Set<UInt8>(), hb = Set<Int>(), mb = Set<Int>()
        for _ in 0..<60 { switch Int.random(in: 0..<7, using: &rng) {
            case 0, 1: let u = [UInt8(4), 5, 0xE0, 0xE1, 0xE3].randomElement()!, dn = !held.contains(u); if dn { held.insert(u) } else { held.remove(u) }; if !r.key(u, dn) { if dn { mac.insert(u) } else { check(mac.remove(u) != nil, "Mac sees a release without a press") } }
            case 2: let b = Int.random(in: 0..<3), dn = !hb.contains(b); if dn { hb.insert(b) } else { hb.remove(b) }; if !r.button(b, dn) { if dn { mb.insert(b) } else { check(mb.remove(b) != nil, "Mac sees a button release without a press") } }
            case 3: r.enter(Double.random(in: 0...1), drag: !hb.isEmpty, times: 6)
            case 4: let s = Double.random(in: -400...400); r.move(s, Double.random(in: -400...400), drag: !hb.isEmpty)
            case 5: r.radio.toggle()
            default: if Bool.random() { r.e.available.toggle() } else { r.wait(0.2) } } }
        for u in held where !r.key(u, false) { check(mac.remove(u) != nil, "final release") }
        for b in hb where !r.button(b, false) { check(mb.remove(b) != nil, "final button release") }
        r.radio = true; r.e.leave("end", at: r.t); r.wait(0.3)
        check(mac.isEmpty && mb.isEmpty, "stuck on the Mac: \(mac) \(mb)"); check((r.lastKeys ?? []).allSatisfy { $0 == 0 } && (r.lastButtons ?? 0) == 0, "stuck on the tablet"); if failures > 5 { break }
    }
    // Words: both languages are complete, and Chinese shows up in English only where it names the language.
    let cjk = { (s: String) in s.unicodeScalars.contains { (0x3000...0x303F).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) || (0xFF00...0xFFEF).contains($0.value) } }
    for w in Words.all { check(!w.zh.isEmpty, "no Chinese for \(w.en)"); check(w == Words.language || !cjk(w.en), "Chinese in the English text \(w.en)") }
    check(Language.from("zh") == .zh && Language.from("fr") == .en && Language.from(nil) == .en && Language.current == .en, "English unless Chinese is chosen")

    // Set-up: every combination has one thing to do next, and only finished steps lack a button for no reason.
    for b in [Setup.Bluetooth.starting, .ask, .refused, .missing, .off, .on] { for a in [false, true] { for t in [Setup.Tablet.none, .away, .linked] {
        let s = Setup(bluetooth: b, accessibility: a, tablet: t, macName: "Mac"), d = s.steps.map(\.done)
        check(d == [b == .on, a, b == .on && t == .linked], "\(s): \(d)"); check(s.steps.allSatisfy { !$0.done || $0.action == nil }, "\(s): a finished step has no button")
        check(s.needed == (b != .on || !a || t == .none), "\(s): opens by itself only when the user has something to do"); check(!s.pairing || b == .on, "\(s): found only with Bluetooth on")
        if ![.starting, .missing].contains(b), !d.allSatisfy({ $0 }) { check(s.steps.first { !$0.done }!.action != nil, "\(s): the next step has a button") }
    } } }

    // Updates: which version is newer, and what GitHub's address says.
    for (a, b, want) in [("0.6", "0.5", true), ("0.10", "0.9", true), ("1.0", "0.9.9", true), ("0.5.1", "0.5", true), ("0.5", "0.5", false), ("0.5.0", "0.5", false), ("0.5", "0.5.0", false), ("0.4", "0.5", false),
                       ("", "0.5", false), ("0.6-beta", "0.5", false), ("0..6", "0.5", false), ("+1", "0.5", false), ("٦", "0.5", false), ("99999999999", "0.5", false)] { check(Release.newer(a, than: b) == want, "\(a) newer than \(b): \(want)") }
    let named = { (s: String) in Release(URL(string: "https://github.com/a/b/releases" + s)!)?.version }
    check(named("/tag/v0.6") == "0.6" && named("/tag/v0.10.1") == "0.10.1", "the version is in the address")
    for s in ["", "/latest", "/tag/latest", "/tag/v", "/tag/v0.6-beta", "/tag/0.6", "/v0.6", "/tag/v0.6/x"] { check(named(s) == nil, "no version in \(s)") }

    print(failures == 0 ? "all checks passed" : "\(failures) failures"); exit(failures == 0 ? 0 : 1)
} }
