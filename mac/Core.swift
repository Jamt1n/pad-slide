// Pure logic: when to cross, who owns a key, and what to send. No system calls, so it can be tested.
import CoreGraphics
import Foundation

struct Config {
    var speed = 2.25            // tablet pixels per Mac point (the tablet draws 1 dp as 2.25 px)
    var width = 3504.0, height = 2190.0
    var pushToEnter = 40.0      // points pushed past the Mac's edge
    var pushToExit = 60.0       // points pushed past the tablet's edge (its position is an estimate)
    var pointsPerNotch = 40.0   // trackpad points per wheel notch
}

/// Android's pointer acceleration, so it can be cancelled on this side. Measured on the tablet:
/// 2.04 px per count when slow; the faster segments are Android's published curve at 800 counts/inch.
enum Acceleration {
    static let mmPerCount = 25.4 / 800
    static let segments: [(maxSpeed: Double, base: Double, offset: Double)] =
        [(32.002, 3.19, 0), (52.83, 4.79, -51.254), (119.124, 7.28, -182.737), (.infinity, 15.04, -1107.556)]
    static let slowGain = 0.64 * 3.19

    /// Tablet speed (px/s) produced by a report speed (counts/s).
    static func pixels(countsPerSecond v: Double) -> Double {
        let mm = v * mmPerCount
        let s = segments.first { mm <= $0.maxSpeed }!
        return 0.64 * (s.base * mm + s.offset) / mmPerCount
    }
    /// Report speed needed for a tablet speed.
    static func counts(pixelsPerSecond p: Double) -> Double {
        for s in segments {
            let mm = (p * mmPerCount / 0.64 - s.offset) / s.base
            if mm <= s.maxSpeed { return mm / mmPerCount }
        }
        return p / slowGain
    }
}

enum Input {
    case motion(dx: Double, dy: Double, x: Double, y: Double, dragging: Bool)
    case button(Int, down: Bool)
    case key(UInt8, down: Bool, repeated: Bool)
    case scroll(v: Double, h: Double)
    case other                                    // trackpad gestures and the like
}

enum Change: Equatable { case entered; case left(x: Double, y: Double, why: String) }

struct Report: Equatable {
    var id: UInt8, bytes: [UInt8]
    static func mouse(_ buttons: UInt8, _ dx: Int, _ dy: Int, wheel: Int = 0, pan: Int = 0) -> Report {
        func le(_ v: Int) -> [UInt8] { let u = UInt16(bitPattern: Int16(max(-32767, min(32767, v)))); return [UInt8(u & 0xFF), UInt8(u >> 8)] }
        func b(_ v: Int) -> UInt8 { UInt8(bitPattern: Int8(max(-127, min(127, v)))) }
        return Report(id: 2, bytes: [buttons] + le(dx) + le(dy) + [b(wheel), b(pan)])
    }
}

struct Engine {
    var config = Config()
    private(set) var tile = CGRect.zero, contacts: [Contact] = []
    var available = false { didSet { if !available && remote { leave("link lost", at: lastTime) } } }
    private(set) var remote = false
    private(set) var changes: [Change] = []

    // Who saw the press: a key released later goes to the same side.
    private var macKeys = Set<UInt8>(), padKeys: [UInt8] = []
    private var macButtons = Set<Int>(), padButtons = Set<Int>(), swallowKeys = Set<UInt8>(), swallowButtons = Set<Int>()

    private enum Op { case move(Double, Double), report(Report), buttons(UInt8), wheel(Int, Int) }
    private var ops: [Op] = []
    private var arrival: Double?                  // when the pointer may be placed after being slammed into the corner
    private var slam: Report?
    private var push = 0.0, lastPush = -1.0, pushEdge: Edge?
    private var door: Contact?                    // where the pointer went over
    private(set) var pad = CGPoint.zero           // estimated pointer position on the tablet
    private var rest = (x: 0.0, y: 0.0), notch = (v: 0.0, h: 0.0)
    private var sentButtons: UInt8 = 0
    private var ctrlTaps: [Double] = [], ctrlAlone = false
    private var lastTime = 0.0, lastMove = 0.0
    static let settle = 0.16                      // the tablet forgets the slam's speed after about 0.1 s

    var idle: Bool { !remote && ops.isEmpty && slam == nil }
    /// The tablet's place on the desktop. Takes effect at the next crossing.
    mutating func arrange(tile: CGRect, displays: [CGRect]) { self.tile = tile; contacts = Layout.contacts(tile, displays); push = 0 }
    mutating func takeChanges() -> [Change] { defer { changes = [] }; return changes }

    /// Returns true when the Mac must not see the event.
    mutating func handle(_ input: Input, at now: Double) -> Bool {
        lastTime = now
        switch input {
        case let .motion(dx, dy, x, y, dragging):
            if !dragging { macButtons = [] }                          // in case a release was never seen
            if remote { moveOnPad(dx, dy, now); return true }
            return tryEnter(dx, dy, x, y, now)
        case let .button(i, down):
            if down {
                guard remote else { macButtons.insert(i); return false }
                padButtons.insert(i); ops.append(.buttons(mask())); return true
            }
            if macButtons.remove(i) != nil { return false }
            if padButtons.remove(i) != nil { ops.append(.buttons(mask())); return true }
            return swallowButtons.remove(i) != nil || remote
        case let .key(u, down, repeated):
            return key(u, down, repeated, now)
        case let .scroll(v, h):
            guard remote else { return false }
            notch.v += v / config.pointsPerNotch; notch.h += h / config.pointsPerNotch
            let (a, b) = (Int(notch.v), Int(notch.h))
            if a != 0 || b != 0 { notch.v -= Double(a); notch.h -= Double(b); ops.append(.wheel(a, b)) }
            return true
        case .other:
            return remote
        }
    }

    mutating func leave(_ why: String, at now: Double) {
        guard remote, let door else { return }
        remote = false; push = 0; arrival = nil; slam = nil
        swallowKeys.formUnion(padKeys); swallowButtons.formUnion(padButtons)
        padKeys = []; padButtons = []
        ops = [.report(keyboard()), .buttons(0)]                      // nothing stays pressed on the tablet
        let along = min(max(desktop(door.edge), door.lo), door.hi - 1), line = door.edge.position(in: door.display)
        let inside = door.edge == .right || door.edge == .bottom ? line - 3 : line + 2
        changes.append(door.edge.vertical ? .left(x: inside, y: along, why: why) : .left(x: along, y: inside, why: why))
    }

    /// The tablet pointer's place along an edge, in desktop points.
    private func desktop(_ e: Edge) -> Double {
        e.vertical ? tile.minY + pad.y / config.height * tile.height : tile.minX + pad.x / config.width * tile.width
    }

    /// Reports to send now. `send` returns false when the radio is busy; the rest is kept for the next call.
    mutating func pump(at now: Double, send: (Report) -> Bool) {
        if let s = slam { guard send(s) else { return }; slam = nil; arrival = now + Self.settle; return }
        if let t = arrival {
            guard now >= t else { return }
            guard send(.mouse(0, Int((jump.x / Acceleration.slowGain).rounded()), Int((jump.y / Acceleration.slowGain).rounded()))) else { return }
            arrival = nil; lastMove = now; return
        }
        var moved = false
        while let op = ops.first {
            switch op {
            case let .report(r): guard send(r) else { return }
            case let .buttons(m): guard send(.mouse(m, 0, 0)) else { return }; sentButtons = m
            case let .wheel(v, h): guard send(.mouse(sentButtons, 0, 0, wheel: v, pan: h)) else { return }
            case let .move(x, y):
                if moved { return }
                let dt = min(max(now - lastMove, 0.008), 0.04), speed = hypot(x, y) / dt
                let k = speed > 0 ? Acceleration.counts(pixelsPerSecond: speed) / speed : 0
                let (cx, cy) = (x * k + rest.x, y * k + rest.y), (ix, iy) = (Int(cx.rounded()), Int(cy.rounded()))
                if ix != 0 || iy != 0 { guard send(.mouse(sentButtons, ix, iy)) else { return } }
                rest = (cx - Double(ix), cy - Double(iy)); lastMove = now; moved = true
            }
            ops.removeFirst()
        }
    }

    // MARK: - Crossing

    private var jump = CGPoint.zero               // from the corner to the entry point, tablet pixels

    private mutating func tryEnter(_ dx: Double, _ dy: Double, _ x: Double, _ y: Double, _ now: Double) -> Bool {
        guard available, macButtons.isEmpty, let c = contacts.first(where: { c in
            let (across, along) = c.edge.vertical ? (x, y) : (y, x)
            return c.edge.outward(dx, dy) > 0 && abs(across - c.edge.position(in: c.display)) <= 1.5 && along >= c.lo && along < c.hi
        }) else { push = 0; return false }
        if now - lastPush > 0.3 || c.edge != pushEdge { push = 0 }
        push += c.edge.outward(dx, dy); lastPush = now; pushEdge = c.edge
        guard push >= config.pushToEnter else { return false }
        remote = true; push = 0; door = c; ops = []; rest = (0, 0); notch = (0, 0); ctrlTaps = []; sentButtons = 0
        let (w, h) = (config.width, config.height)
        switch c.edge {
        case .right: pad = CGPoint(x: 8, y: (y - tile.minY) / tile.height * h)
        case .left: pad = CGPoint(x: w - 8, y: (y - tile.minY) / tile.height * h)
        case .bottom: pad = CGPoint(x: (x - tile.minX) / tile.width * w, y: 8)
        case .top: pad = CGPoint(x: (x - tile.minX) / tile.width * w, y: h - 8)
        }
        let farX = c.edge == .left, farY = c.edge == .top             // which corner to start from
        slam = .mouse(0, farX ? 32000 : -32000, farY ? 32000 : -32000)
        jump = CGPoint(x: farX ? pad.x - w : pad.x, y: farY ? pad.y - h : pad.y)
        changes.append(.entered)
        return true
    }

    private mutating func moveOnPad(_ dx: Double, _ dy: Double, _ now: Double) {
        let (px, py) = (dx * config.speed, dy * config.speed)
        if case let .move(x, y)? = ops.last { ops[ops.count - 1] = .move(x + px, y + py) } else { ops.append(.move(px, py)) }
        let (x, y) = (pad.x + px, pad.y + py)
        pad = CGPoint(x: min(max(x, 0), config.width), y: min(max(y, 0), config.height))
        // How far this movement went past the tablet's edge that faces a display.
        func over(_ e: Edge) -> Double { switch e { case .right: -x; case .left: x - config.width; case .bottom: -y; case .top: y - config.height } }
        let edge = contacts.map(\.edge).first { over($0) > 0 && $0.outward(dx, dy) < 0 }
        if edge == nil || edge != pushEdge || now - lastPush > 0.5 { push = 0 }
        lastPush = now; pushEdge = edge
        guard let edge else { return }
        push += over(edge) / config.speed
        guard push >= config.pushToExit, padButtons.isEmpty else { return }
        // The position is an estimate: go to the nearest place that touches rather than refuse.
        let at = desktop(edge)
        door = contacts.filter { $0.edge == edge }.min { max($0.lo - at, at - $0.hi, 0) < max($1.lo - at, at - $1.hi, 0) }
        leave("pushed back", at: now)
    }

    // MARK: - Keys

    private mutating func key(_ u: UInt8, _ down: Bool, _ repeated: Bool, _ now: Double) -> Bool {
        if remote { watchCtrl(u, down, now) }
        if down {
            guard remote else { macKeys.insert(u); return false }
            if repeated, macKeys.contains(u) { return false }         // still held since before crossing
            macKeys.remove(u)                                         // a new press: its old release was never seen
            if !padKeys.contains(u) { padKeys.append(u); ops.append(.report(keyboard())) }
            return true
        }
        if macKeys.remove(u) != nil { return false }
        if let i = padKeys.firstIndex(of: u) { padKeys.remove(at: i); ops.append(.report(keyboard())); return true }
        return swallowKeys.remove(u) != nil || remote
    }

    /// Left Ctrl tapped three times on its own always returns to the Mac.
    private mutating func watchCtrl(_ u: UInt8, _ down: Bool, _ now: Double) {
        guard u == 0xE0 else { ctrlAlone = false; ctrlTaps = []; return }
        if down { ctrlAlone = true; return }
        guard ctrlAlone else { return }
        ctrlAlone = false
        ctrlTaps = ctrlTaps.filter { now - $0 < 1.2 } + [now]
        if ctrlTaps.count >= 3 { ctrlTaps = []; leave("left Ctrl three times", at: now) }
    }

    private func mask() -> UInt8 { padButtons.reduce(0) { $1 < 5 ? $0 | (1 << UInt8($1)) : $0 } }

    private func keyboard() -> Report {
        var mods: UInt8 = 0, keys: [UInt8] = []
        for u in padKeys {
            switch u {
            case 0xE3: mods |= 1 << 0                                 // left Command acts as Ctrl (copy, paste, …)
            case 0xE7: mods |= 1 << 3                                 // right Command acts as the Android/Windows key
            case 0xE0...0xE7: mods |= 1 << (u - 0xE0)
            default: if keys.count < 6 { keys.append(u) }
            }
        }
        return Report(id: 1, bytes: [mods, 0] + keys + Array(repeating: 0, count: 6 - keys.count))
    }
}

/// Mac key position → USB key code. Positions, not letters, so the tablet's own input method decides the text.
let keyUsages: [Int64: UInt8] = [
    0x00: 0x04, 0x01: 0x16, 0x02: 0x07, 0x03: 0x09, 0x04: 0x0B, 0x05: 0x0A, 0x06: 0x1D, 0x07: 0x1B, 0x08: 0x06, 0x09: 0x19,
    0x0A: 0x64, 0x0B: 0x05, 0x0C: 0x14, 0x0D: 0x1A, 0x0E: 0x08, 0x0F: 0x15, 0x10: 0x1C, 0x11: 0x17, 0x12: 0x1E, 0x13: 0x1F,
    0x14: 0x20, 0x15: 0x21, 0x16: 0x23, 0x17: 0x22, 0x18: 0x2E, 0x19: 0x26, 0x1A: 0x24, 0x1B: 0x2D, 0x1C: 0x25, 0x1D: 0x27,
    0x1E: 0x30, 0x1F: 0x12, 0x20: 0x18, 0x21: 0x2F, 0x22: 0x0C, 0x23: 0x13, 0x24: 0x28, 0x25: 0x0F, 0x26: 0x0D, 0x27: 0x34,
    0x28: 0x0E, 0x29: 0x33, 0x2A: 0x31, 0x2B: 0x36, 0x2C: 0x38, 0x2D: 0x11, 0x2E: 0x10, 0x2F: 0x37, 0x30: 0x2B, 0x31: 0x2C,
    0x32: 0x35, 0x33: 0x2A, 0x35: 0x29, 0x36: 0xE7, 0x37: 0xE3, 0x38: 0xE1, 0x39: 0x39, 0x3A: 0xE2, 0x3B: 0xE0, 0x3C: 0xE5,
    0x3D: 0xE6, 0x3E: 0xE4, 0x41: 0x63, 0x43: 0x55, 0x45: 0x57, 0x47: 0x53, 0x4B: 0x54, 0x4C: 0x58, 0x4E: 0x56, 0x51: 0x67,
    0x52: 0x62, 0x53: 0x59, 0x54: 0x5A, 0x55: 0x5B, 0x56: 0x5C, 0x57: 0x5D, 0x58: 0x5E, 0x59: 0x5F, 0x5B: 0x60, 0x5C: 0x61,
    0x60: 0x3E, 0x61: 0x3F, 0x62: 0x40, 0x63: 0x3C, 0x64: 0x41, 0x65: 0x42, 0x67: 0x44, 0x69: 0x68, 0x6B: 0x69, 0x6D: 0x43,
    0x6E: 0x65, 0x6F: 0x45, 0x71: 0x6A, 0x72: 0x49, 0x73: 0x4A, 0x74: 0x4B, 0x75: 0x4C, 0x76: 0x3D, 0x77: 0x4D, 0x78: 0x3B,
    0x79: 0x4E, 0x7A: 0x3A, 0x7B: 0x50, 0x7C: 0x4F, 0x7D: 0x51, 0x7E: 0x52,
]
