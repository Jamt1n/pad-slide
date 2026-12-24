// Pure geometry of the arrangement: where the tablet sits next to the displays and where the pointer may cross.
// Desktop points, y down (CGDisplayBounds). Keep in step with ../win/src/layout.rs.
import CoreGraphics

/// An edge of a display.
enum Edge: Int, CaseIterable {
    case left, right, top, bottom
    var vertical: Bool { self == .left || self == .right }          // the edge line runs up and down
    /// How far a movement goes out through this edge.
    func outward(_ dx: Double, _ dy: Double) -> Double { switch self { case .left: -dx; case .right: dx; case .top: -dy; case .bottom: dy } }
    func position(in r: CGRect) -> Double { switch self { case .left: r.minX; case .right: r.maxX; case .top: r.minY; case .bottom: r.maxY } }
    var opposite: Edge { switch self { case .left: .right; case .right: .left; case .top: .bottom; case .bottom: .top } }
    /// Start and end of a rectangle along this edge.
    func span(_ r: CGRect) -> (lo: Double, hi: Double) { vertical ? (r.minY, r.maxY) : (r.minX, r.maxX) }
}

/// A stretch where the tablet touches a display.
struct Contact: Equatable {
    var display: CGRect, edge: Edge, lo: Double, hi: Double
    /// The pointer is against the edge here.
    func touches(_ x: Double, _ y: Double) -> Bool {
        let (across, along) = edge.vertical ? (x, y) : (y, x)
        return abs(across - edge.position(in: display)) <= 1.5 && along >= lo && along < hi
    }
}

enum Layout {
    static let pixelsPerPoint = 2.25              // drawn size of the tablet: how far the mouse travels to cross it at medium speed
    static let minTouch = 80.0, magnet = 40.0

    static func tile(width: Double, height: Double) -> CGSize { CGSize(width: (width / pixelsPerPoint).rounded(), height: (height / pixelsPerPoint).rounded()) }

    static func contacts(_ tile: CGRect, _ displays: [CGRect]) -> [Contact] {
        displays.flatMap { d in Edge.allCases.compactMap { e -> Contact? in
            guard abs(e.position(in: d) - e.opposite.position(in: tile)) < 0.5 else { return nil }
            let (a, b) = (e.span(d), e.span(tile)), lo = max(a.lo, b.lo), hi = min(a.hi, b.hi)
            return hi - lo >= 1 ? Contact(display: d, edge: e, lo: lo, hi: hi) : nil
        } }
    }

    /// Where to put the Mac's cursor while the pointer is on the tablet. Its arrow hangs down and to the right of its tip,
    /// so at a right or bottom edge only a thin line of it is left on the screen: there it stays (nil).
    static func outOfSight(from door: Edge, _ displays: [CGRect]) -> CGPoint? {
        guard door == .left || door == .top else { return nil }
        return displays.max { $0.maxX < $1.maxX }.map { CGPoint(x: $0.maxX - 0.02, y: $0.midY) }
    }

    /// The nearest place where the tile touches a display and overlaps none; lines up with corners and centres when close.
    static func snap(_ t: CGRect, _ displays: [CGRect]) -> CGRect {
        var best = t, bestCost = Double.infinity
        for d in displays { for e in Edge.allCases {
            let (lo, hi) = e.span(d), want = e.span(t).lo, len = e.span(t).hi - want, keep = min(minTouch, len, hi - lo)
            let low = lo - len + keep, high = hi - keep, free = min(max(want, low), high)
            var stops = [(free, 0.0)] + [lo, hi - len, (lo + hi - len) / 2].filter { abs($0 - free) < magnet }.map { ($0, magnet) }
            for o in displays where o != d { stops += [e.span(o).lo - len, e.span(o).hi].filter { $0 >= low && $0 <= high }.map { ($0, 0) } }
            for (s, bonus) in stops {
                let p = e.position(in: d)
                let r = switch e {
                case .right: CGRect(x: p, y: s, width: t.width, height: t.height)
                case .left: CGRect(x: p - t.width, y: s, width: t.width, height: t.height)
                case .bottom: CGRect(x: s, y: p, width: t.width, height: t.height)
                case .top: CGRect(x: s, y: p - t.height, width: t.width, height: t.height)
                }
                let inner = r.insetBy(dx: 0.5, dy: 0.5), cost = hypot(r.minX - t.minX, r.minY - t.minY) - bonus
                if cost < bestCost, !displays.contains(where: { $0.intersects(inner) }) { best = r; bestCost = cost }
            }
        } }
        return best
    }
}
