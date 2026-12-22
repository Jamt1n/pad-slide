//! Where the tablet sits next to the displays and where the pointer may cross. Same rules as ../../mac/Layout.swift.

#[derive(Clone, Copy, Debug, PartialEq, Default)]
pub struct Rect { pub x: f64, pub y: f64, pub w: f64, pub h: f64 }

impl Rect {
    pub fn right(&self) -> f64 { self.x + self.w }
    pub fn bottom(&self) -> f64 { self.y + self.h }
    fn overlaps(&self, o: &Rect) -> bool { self.x < o.right() - 0.5 && self.right() - 0.5 > o.x && self.y < o.bottom() - 0.5 && self.bottom() - 0.5 > o.y }
}

/// An edge of a display.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Edge { Left, Right, Top, Bottom }

impl Edge {
    pub const ALL: [Edge; 4] = [Edge::Left, Edge::Right, Edge::Top, Edge::Bottom];
    /// The edge line runs up and down.
    pub fn vertical(self) -> bool { matches!(self, Edge::Left | Edge::Right) }
    /// How far a movement goes out through this edge.
    pub fn outward(self, dx: f64, dy: f64) -> f64 { match self { Edge::Left => -dx, Edge::Right => dx, Edge::Top => -dy, Edge::Bottom => dy } }
    pub fn position(self, r: &Rect) -> f64 { match self { Edge::Left => r.x, Edge::Right => r.right(), Edge::Top => r.y, Edge::Bottom => r.bottom() } }
    fn opposite(self) -> Edge { match self { Edge::Left => Edge::Right, Edge::Right => Edge::Left, Edge::Top => Edge::Bottom, Edge::Bottom => Edge::Top } }
    /// Start and end of a rectangle along this edge.
    fn span(self, r: &Rect) -> (f64, f64) { if self.vertical() { (r.y, r.bottom()) } else { (r.x, r.right()) } }
}

/// A stretch where the tablet touches a display.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Contact { pub display: Rect, pub edge: Edge, pub lo: f64, pub hi: f64 }

pub const PIXELS_PER_POINT: f64 = 2.25;
const MIN_TOUCH: f64 = 80.0;
const MAGNET: f64 = 40.0;

pub fn contacts(tile: &Rect, displays: &[Rect]) -> Vec<Contact> {
    let mut out = vec![];
    for d in displays {
        for e in Edge::ALL {
            if (e.position(d) - e.opposite().position(tile)).abs() >= 0.5 { continue }
            let (a, b) = (e.span(d), e.span(tile));
            let (lo, hi) = (a.0.max(b.0), a.1.min(b.1));
            if hi - lo >= 1.0 { out.push(Contact { display: *d, edge: e, lo, hi }) }
        }
    }
    out
}

/// The nearest place where the tile touches a display and overlaps none; lines up with corners and centres when close.
pub fn snap(t: &Rect, displays: &[Rect]) -> Rect {
    let (mut best, mut best_cost) = (*t, f64::INFINITY);
    for (i, d) in displays.iter().enumerate() {
        for e in Edge::ALL {
            let ((lo, hi), (want, end)) = (e.span(d), e.span(t));
            let len = end - want;
            let keep = MIN_TOUCH.min(len).min(hi - lo);
            let (low, high) = (lo - len + keep, hi - keep);
            let free = want.max(low).min(high);
            let mut stops = vec![(free, 0.0)];
            stops.extend([lo, hi - len, (lo + hi - len) / 2.0].into_iter().filter(|s| (s - free).abs() < MAGNET).map(|s| (s, MAGNET)));
            for (j, o) in displays.iter().enumerate() {
                if i != j { let (a, b) = e.span(o); stops.extend([a - len, b].into_iter().filter(|s| *s >= low && *s <= high).map(|s| (s, 0.0))) }
            }
            for (s, bonus) in stops {
                let p = e.position(d);
                let (x, y) = match e { Edge::Right => (p, s), Edge::Left => (p - t.w, s), Edge::Bottom => (s, p), Edge::Top => (s, p - t.h) };
                let r = Rect { x, y, ..*t };
                let cost = (x - t.x).hypot(y - t.y) - bonus;
                if cost < best_cost && !displays.iter().any(|o| r.overlaps(o)) { best = r; best_cost = cost }
            }
        }
    }
    best
}
