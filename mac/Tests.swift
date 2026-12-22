import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) { if !ok { failures += 1; print("FAIL line \(line): \(what)") } }

/// Drives the engine on a fake clock against a fake tablet.
struct Rig {
    var e = Engine(), t = 100.0, sent: [Report] = [], radio = true
    init(_ side: Side = .right) { e.config.side = side; e.displays = [CGRect(x: 0, y: 0, width: 2560, height: 1440)]; e.available = true }
    mutating func wait(_ s: Double) { for _ in 0..<max(1, Int((s / 0.01).rounded())) { t += 0.01; pump() } }
    mutating func pump() { let ok = radio; var out: [Report] = []; e.pump(at: t) { if ok { out.append($0) }; return ok }; sent += out }
    @discardableResult mutating func move(_ dx: Double, _ dy: Double, x: Double = 2559, y: Double = 720, drag: Bool = false) -> Bool { let s = e.handle(.motion(dx: dx, dy: dy, x: x, y: y, dragging: drag), at: t); wait(0.01); return s }
    @discardableResult mutating func key(_ u: UInt8, _ d: Bool, again: Bool = false) -> Bool { let s = e.handle(.key(u, down: d, repeated: again), at: t); wait(0.01); return s }
    @discardableResult mutating func button(_ i: Int, _ d: Bool) -> Bool { let s = e.handle(.button(i, down: d), at: t); wait(0.01); return s }
    mutating func enter(y: Double = 720, drag: Bool = false) { for _ in 0..<5 { move(e.config.side == .right ? 10 : -10, 0, x: e.config.side == .right ? 2559 : 0, y: y, drag: drag) }; wait(0.3) }
    var lastKeys: [UInt8]? { sent.last { $0.id == 1 }?.bytes }
    var lastButtons: UInt8? { sent.last { $0.id == 2 }?.bytes[0] }
    /// Total counts sent, ignoring the slam and the placement.
    func travel(from i: Int) -> (Int, Int) { sent[i...].filter { $0.id == 2 }.reduce((0, 0)) { a, r in (a.0 + Int(Int16(bitPattern: UInt16(r.bytes[1]) | UInt16(r.bytes[2]) << 8)), a.1 + Int(Int16(bitPattern: UInt16(r.bytes[3]) | UInt16(r.bytes[4]) << 8))) } }
}

@main struct Tests { static func main() {
    // Acceleration: the inverse undoes the curve everywhere, and slow motion is the measured 2.04 px/count.
    for p in stride(from: 50.0, through: 30000, by: 250) { let v = Acceleration.counts(pixelsPerSecond: p); check(abs(Acceleration.pixels(countsPerSecond: v) - p) < 0.01 * p, "inverse at \(p) px/s") }
    check(abs(Acceleration.pixels(countsPerSecond: 333) / 333 - 2.0416) < 0.001, "slow gain")

    // Crossing needs a deliberate push at the outer edge.
    var r = Rig(); check(!r.move(30, 0), "a small push stays"); check(!r.e.remote, "not yet"); r.wait(0.5); r.move(30, 0); check(!r.e.remote, "separate small pushes do not add up")
    r = Rig(); for _ in 0..<9 { r.move(50, 0, x: 1200) }; check(!r.e.remote, "mid-screen motion never crosses")
    r = Rig(); r.button(0, true); r.enter(drag: true); check(!r.e.remote, "a drag never crosses"); r.enter(); check(r.e.remote, "a missed release does not block crossing for good")
    r = Rig(); r.e.available = false; r.enter(); check(!r.e.remote, "no crossing while the tablet is away")
    r = Rig(); r.e.displays.append(CGRect(x: 2560, y: 0, width: 1920, height: 1080)); r.enter(y: 500); check(!r.e.remote, "an inner edge between displays never crosses")
    r = Rig(); r.e.displays.append(CGRect(x: 2560, y: 0, width: 1920, height: 1080)); r.enter(y: 1300); check(r.e.remote, "but crosses below the shorter display")

    // Entering: slam to the corner, wait, then one jump to the matching height.
    r = Rig(); r.enter(y: 360); check(r.e.remote && r.e.takeChanges() == [.entered], "entered")
    check(r.sent[0] == .mouse(0, -32000, -32000), "slam first"); check(r.sent[1] == .mouse(0, 4, Int((547.5 / Acceleration.slowGain).rounded())), "then a quarter down: \(r.sent[1])")
    r = Rig(); while !r.e.remote { r.move(10, 0) }; r.wait(0.1); check(r.sent.count == 1, "nothing but the slam for the first 0.1 s"); r.wait(0.1); check(r.sent.count == 2, "then the placement")
    r = Rig(); r.key(0x04, true); r.enter(); check(r.key(0x04, true) && r.lastKeys?[2] == 4, "a missed release does not leak the next press to the Mac"); check(r.key(0x04, false) && r.lastKeys?[2] == 0, "and its release goes to the tablet too")
    r = Rig(.left); r.enter(); check(r.e.remote && r.sent[0] == .mouse(0, 32000, -32000) && r.sent[1].bytes[1] == 0xFC, "left side enters at the tablet's right edge")

    // Motion: swallowed, nothing lost, 2.25 px per point.
    r = Rig(); r.enter(); var i = r.sent.count; for _ in 0..<200 { check(r.move(1, 0.5), "swallowed") }; r.wait(0.05)
    var d = r.travel(from: i); check(abs(Double(d.0) * 2.0416 - 450) < 5 && abs(Double(d.1) * 2.0416 - 225) < 5, "200 pt right → 450 px: \(d)")
    i = r.sent.count; r.radio = false; for _ in 0..<20 { r.move(1, 0) }; r.radio = true; r.wait(0.1); d = r.travel(from: i); check(d.0 > 15 && d.0 < 25, "motion survives a busy radio: \(d)")

    // Returning: only after pushing past the tablet's near edge.
    r = Rig(); r.enter(); r.move(100, 0); r.wait(0.1); r.move(-90, 0); check(r.e.remote, "still inside"); r.move(-50, 0); check(r.e.remote, "at the edge, small push"); r.move(-60, 0)
    check(!r.e.remote, "pushed back"); if case let .left(x, y, _)? = r.e.takeChanges().last { check(x == 2557 && abs(y - 720) < 2, "back at the same height: \(x),\(y)") } else { check(false, "left event") }
    r = Rig(.left); r.enter(); r.move(200, 0); check(!r.e.remote, "left side returns to the right")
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
        var r = Rig(), held = Set<UInt8>(), mac = Set<UInt8>(), hb = Set<Int>(), mb = Set<Int>()
        for _ in 0..<60 { switch Int.random(in: 0..<7, using: &rng) {
            case 0, 1: let u = [UInt8(4), 5, 0xE0, 0xE1, 0xE3].randomElement()!, dn = !held.contains(u); if dn { held.insert(u) } else { held.remove(u) }; if !r.key(u, dn) { if dn { mac.insert(u) } else { check(mac.remove(u) != nil, "Mac sees a release without a press") } }
            case 2: let b = Int.random(in: 0..<3), dn = !hb.contains(b); if dn { hb.insert(b) } else { hb.remove(b) }; if !r.button(b, dn) { if dn { mb.insert(b) } else { check(mb.remove(b) != nil, "Mac sees a button release without a press") } }
            case 3: r.move(60, 3, drag: !hb.isEmpty)
            case 4: r.move(-80, -3, drag: !hb.isEmpty)
            case 5: r.radio.toggle()
            default: if Bool.random() { r.e.available.toggle() } else { r.wait(0.2) } } }
        for u in held where !r.key(u, false) { check(mac.remove(u) != nil, "final release") }
        for b in hb where !r.button(b, false) { check(mb.remove(b) != nil, "final button release") }
        r.radio = true; r.e.leave("end", at: r.t); r.wait(0.3)
        check(mac.isEmpty && mb.isEmpty, "stuck on the Mac: \(mac) \(mb)"); check((r.lastKeys ?? []).allSatisfy { $0 == 0 } && (r.lastButtons ?? 0) == 0, "stuck on the tablet"); if failures > 5 { break }
    }
    print(failures == 0 ? "all checks passed" : "\(failures) failures"); exit(failures == 0 ? 0 : 1)
} }
