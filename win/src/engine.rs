//! When to cross, who owns a key, and what to send. No system calls. Same rules as ../../mac/Core.swift;
//! `cargo test` replays sessions recorded from that file.
use crate::layout::{self, Contact, Edge, Rect};
use std::collections::{BTreeSet, VecDeque};

#[derive(Clone, Copy)]
pub struct Config {
    pub speed: f64, // tablet pixels per desktop unit
    pub width: f64,
    pub height: f64,
    pub push_to_enter: f64,
    pub push_to_exit: f64,
    pub units_per_notch: f64,
    pub command_is_ctrl: bool, // left GUI key acts as Ctrl (Mac keyboards)
}

impl Default for Config {
    fn default() -> Self { Config { speed: 2.25, width: 3504.0, height: 2190.0, push_to_enter: 1.0, push_to_exit: 8.0, units_per_notch: 40.0, command_is_ctrl: true } }
}

/// Android's pointer acceleration, cancelled on this side. 2.04 px per count when slow (measured on the tablet).
const MM: f64 = 25.4 / 800.0;
const SLOW_GAIN: f64 = 0.64 * 3.19;
fn counts_per_second(pixels: f64) -> f64 {
    for (max, base, offset) in [(32.002, 3.19, 0.0), (52.83, 4.79, -51.254), (119.124, 7.28, -182.737), (f64::INFINITY, 15.04, -1107.556)] {
        let mm = (pixels * MM / 0.64 - offset) / base;
        if mm <= max { return mm / MM }
    }
    unreachable!()
}

#[derive(Clone, Copy, Debug)]
pub enum Input {
    Motion { dx: f64, dy: f64, x: f64, y: f64, dragging: bool },
    Button(u8, bool),
    Key { usage: u8, down: bool, repeated: bool },
    Scroll { v: f64, h: f64 },
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Why { PushedBack, CtrlTaps, LinkLost, Asked }
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Change { Entered, Left { x: f64, y: f64, why: Why } }

#[derive(Clone, Debug, PartialEq)]
pub struct Report { pub id: u8, pub bytes: Vec<u8> }

pub fn mouse(buttons: u8, dx: i32, dy: i32, wheel: i32, pan: i32) -> Report {
    let mut b = vec![buttons];
    for v in [dx, dy] { b.extend((v.clamp(-32767, 32767) as i16).to_le_bytes()) }
    for v in [wheel, pan] { b.push(v.clamp(-127, 127) as i8 as u8) }
    Report { id: 2, bytes: b }
}

enum Op { Move(f64, f64), Report(Report), Buttons(u8), Wheel(i32, i32), Park, Place(i32, i32) }

#[derive(Default)]
pub struct Engine {
    pub config: Config,
    tile: Rect,
    contacts: Vec<Contact>,
    available: bool,
    remote: bool,
    changes: Vec<Change>,
    // Who saw the press: a key released later goes to the same side.
    local_keys: BTreeSet<u8>, pad_keys: Vec<u8>, swallow_keys: BTreeSet<u8>,
    local_buttons: BTreeSet<u8>, pad_buttons: BTreeSet<u8>, swallow_buttons: BTreeSet<u8>,
    ops: VecDeque<Op>,
    parked: Option<f64>, // when the tablet's pointer was put in its corner; None = nobody knows where it is
    push: f64, last_push: f64, push_edge: Option<Edge>,
    door: Option<Contact>, // where the pointer went over
    pad: (f64, f64),       // estimated pointer position on the tablet
    rest: (f64, f64), notch: (f64, f64),
    sent_buttons: u8, sent_keys: bool, // what the tablet still sees pressed
    ctrl_taps: Vec<f64>, ctrl_alone: bool,
    last_move: f64,
    settle: f64, last_sent: Option<f64>,
}

// The tablet forgets how fast the last report was after about 0.1 s, and the radio may hold a report back for as long.
// After a rest the radio sleeps, and waking up takes it another 0.2 s.
const SETTLE: f64 = 0.25;
const SLOW_SETTLE: f64 = 0.4;
const SLEEP: f64 = 5.0;

impl Engine {
    pub fn remote(&self) -> bool { self.remote }
    pub fn available(&self) -> bool { self.available }
    pub fn contacts(&self) -> &[Contact] { &self.contacts }
    pub fn tile(&self) -> Rect { self.tile }
    pub fn idle(&self) -> bool { !self.remote && self.ops.is_empty() }
    pub fn take_changes(&mut self) -> Vec<Change> { std::mem::take(&mut self.changes) }
    pub fn arrange(&mut self, tile: Rect, displays: &[Rect]) { self.tile = tile; self.contacts = layout::contacts(&tile, displays); self.push = 0.0 }
    pub fn set_available(&mut self, on: bool) { self.available = on; if !on { self.leave(Why::LinkLost) } }
    /// The link is gone, and with it what was pressed and where the pointer is.
    pub fn unlink(&mut self) { self.leave(Why::LinkLost); self.ops.clear(); self.parked = None; self.sent_buttons = 0; self.sent_keys = false }
    /// The tablet's pointer may have moved by itself, as it does when the tablet is turned.
    pub fn unpark(&mut self) { self.parked = None }

    /// Returns true when this computer must not see the event.
    pub fn handle(&mut self, input: Input, now: f64) -> bool {
        match input {
            Input::Motion { dx, dy, x, y, dragging } => {
                if !dragging { self.local_buttons.clear() } // in case a release was never seen
                if self.remote { self.move_on_pad(dx, dy, now); return true }
                self.try_enter(dx, dy, x, y, now)
            }
            Input::Button(i, true) => {
                if !self.remote { self.local_buttons.insert(i); return false }
                self.pad_buttons.insert(i); self.ops.push_back(Op::Buttons(self.mask())); true
            }
            Input::Button(i, false) => {
                if self.local_buttons.remove(&i) { return false }
                if self.pad_buttons.remove(&i) { self.ops.push_back(Op::Buttons(self.mask())); return true }
                self.swallow_buttons.remove(&i) || self.remote
            }
            Input::Key { usage, down, repeated } => self.key(usage, down, repeated, now),
            Input::Scroll { v, h } => {
                if !self.remote { return false }
                self.notch.0 += v / self.config.units_per_notch; self.notch.1 += h / self.config.units_per_notch;
                let (a, b) = (self.notch.0.trunc(), self.notch.1.trunc());
                if a != 0.0 || b != 0.0 { self.notch.0 -= a; self.notch.1 -= b; self.ops.push_back(Op::Wheel(a as i32, b as i32)) }
                true
            }
        }
    }

    pub fn leave(&mut self, why: Why) {
        let (true, Some(door)) = (self.remote, self.door) else { return };
        self.remote = false; self.push = 0.0;
        self.swallow_keys.extend(self.pad_keys.drain(..)); self.swallow_buttons.append(&mut self.pad_buttons);
        // Nothing stays pressed on the tablet, and its pointer goes out of sight: mostly that is a single report, so it happens at once.
        self.ops.clear();
        if self.sent_keys { let up = self.keyboard(); self.ops.push_back(Op::Report(up)) }
        if self.sent_buttons != 0 { self.ops.push_back(Op::Buttons(0)) }
        self.ops.push_back(Op::Park);
        let along = self.desktop(door.edge).max(door.lo).min(door.hi - 1.0);
        let line = door.edge.position(&door.display);
        let inside = if matches!(door.edge, Edge::Right | Edge::Bottom) { line - 3.0 } else { line + 2.0 };
        let (x, y) = if door.edge.vertical() { (inside, along) } else { (along, inside) };
        self.changes.push(Change::Left { x, y, why });
    }

    /// The tablet pointer's place along an edge, in desktop units.
    fn desktop(&self, e: Edge) -> f64 {
        if e.vertical() { self.tile.y + self.pad.1 / self.config.height * self.tile.h } else { self.tile.x + self.pad.0 / self.config.width * self.tile.w }
    }

    /// Reports to send now. `send` returns false when the radio is busy; the rest is kept for the next call.
    pub fn pump(&mut self, now: f64, mut send: impl FnMut(Report) -> bool) {
        let mut moved = false;
        while let Some(op) = self.ops.front() {
            match op {
                Op::Report(r) => { if !send(r.clone()) { return } self.sent_keys = r.bytes.iter().any(|b| *b != 0) }
                Op::Buttons(m) => { let m = *m; if !send(mouse(m, 0, 0, 0, 0)) { return } self.sent_buttons = m }
                // The bottom right corner: the arrow hangs down and to the right of its tip, so nothing of it is on the screen there.
                Op::Park => { if !send(mouse(0, 32000, 32000, 0, 0)) { return } self.parked = Some(now); self.settle = if self.asleep(now) { SLOW_SETTLE } else { SETTLE } }
                Op::Place(x, y) => {
                    // After a rest the tablet moves its pointer by exactly the slow gain, however far that is.
                    if !self.parked.is_some_and(|t| now - t >= self.settle) || !send(mouse(self.sent_buttons, *x, *y, 0, 0)) { return }
                    self.parked = None; self.last_move = now; moved = true;
                }
                Op::Wheel(v, h) => if !send(mouse(self.sent_buttons, 0, 0, *v, *h)) { return },
                Op::Move(x, y) => {
                    if moved { return }
                    let dt = (now - self.last_move).max(0.008).min(0.04);
                    let speed = x.hypot(*y) / dt;
                    let k = if speed > 0.0 { counts_per_second(speed) / speed } else { 0.0 };
                    let (cx, cy) = (x * k + self.rest.0, y * k + self.rest.1);
                    let (ix, iy) = (cx.round(), cy.round());
                    if (ix != 0.0 || iy != 0.0) && !send(mouse(self.sent_buttons, ix as i32, iy as i32, 0, 0)) { return }
                    self.rest = (cx - ix, cy - iy); self.last_move = now; moved = true;
                }
            }
            self.ops.pop_front(); self.last_sent = Some(now);
        }
    }

    fn asleep(&self, now: f64) -> bool { self.last_sent.is_none_or(|t| now - t > SLEEP) }

    fn try_enter(&mut self, dx: f64, dy: f64, x: f64, y: f64, now: f64) -> bool {
        let door = |reach: f64| self.contacts.iter().copied().find(|c| {
            let (across, along) = if c.edge.vertical() { (x, y) } else { (y, x) };
            c.edge.outward(dx, dy) > 0.0 && (across - c.edge.position(&c.display)).abs() <= reach && along >= c.lo && along < c.hi
        });
        let (found, near) = (door(1.5), door(300.0).is_some());
        let (true, true, Some(c)) = (self.available, self.local_buttons.is_empty(), found) else {
            self.push = 0.0;
            // On the way to the tablet: wake the radio, and have the tablet's pointer in its corner, before the crossing needs them.
            if near && self.available && self.local_buttons.is_empty() && self.ops.is_empty() && (self.parked.is_none() || self.asleep(now)) {
                self.ops.push_back(if self.parked.is_none() { Op::Park } else { Op::Buttons(0) });
            }
            return false
        };
        if now - self.last_push > 0.3 || self.push_edge != Some(c.edge) { self.push = 0.0 }
        self.push += c.edge.outward(dx, dy); self.last_push = now; self.push_edge = Some(c.edge);
        if self.push < self.config.push_to_enter { return false }
        self.remote = true; self.push = 0.0; self.door = Some(c);
        self.rest = (0.0, 0.0); self.notch = (0.0, 0.0); self.ctrl_taps.clear();
        let (w, h, t) = (self.config.width, self.config.height, self.tile);
        let (fx, fy) = ((x - t.x) / t.w * w, (y - t.y) / t.h * h);
        self.pad = match c.edge { Edge::Right => (0.0, fy), Edge::Left => (w - 8.0, fy), Edge::Bottom => (fx, 0.0), Edge::Top => (fx, h - 8.0) };
        // From the corner to there in one report. An edge across the tablet is overshot: the tablet stops the pointer at it.
        let counts = |to: f64, size: f64| if to == 0.0 { -32000 } else { ((to - (size - 1.0)) / SLOW_GAIN).round() as i32 };
        if self.parked.is_none() && !self.ops.iter().any(|o| matches!(o, Op::Park)) { self.ops.push_back(Op::Park) }
        self.ops.push_back(Op::Place(counts(self.pad.0, w), counts(self.pad.1, h)));
        self.changes.push(Change::Entered);
        true
    }

    fn move_on_pad(&mut self, dx: f64, dy: f64, now: f64) {
        let (px, py) = (dx * self.config.speed, dy * self.config.speed);
        if let Some(Op::Move(x, y)) = self.ops.back_mut() { *x += px; *y += py } else { self.ops.push_back(Op::Move(px, py)) }
        let (x, y, w, h) = (self.pad.0 + px, self.pad.1 + py, self.config.width, self.config.height);
        self.pad = (x.max(0.0).min(w), y.max(0.0).min(h));
        // How far this movement went past the tablet's edge that faces a display.
        let over = |e: Edge| match e { Edge::Right => -x, Edge::Left => x - w, Edge::Bottom => -y, Edge::Top => y - h };
        let edge = self.contacts.iter().map(|c| c.edge).find(|e| over(*e) > 0.0 && e.outward(dx, dy) < 0.0);
        if edge.is_none() || edge != self.push_edge || now - self.last_push > 0.5 { self.push = 0.0 }
        self.last_push = now; self.push_edge = edge;
        let Some(edge) = edge else { return };
        self.push += over(edge) / self.config.speed;
        if self.push < self.config.push_to_exit || !self.pad_buttons.is_empty() { return }
        // The position is an estimate: go to the nearest place that touches rather than refuse.
        let at = self.desktop(edge);
        let far = |c: &Contact| (c.lo - at).max(at - c.hi).max(0.0);
        let mut best: Option<Contact> = None;
        for c in self.contacts.iter().filter(|c| c.edge == edge) { if best.is_none_or(|b| far(c) < far(&b)) { best = Some(*c) } }
        self.door = best;
        self.leave(Why::PushedBack);
    }

    fn key(&mut self, u: u8, down: bool, repeated: bool, now: f64) -> bool {
        if self.remote { self.watch_ctrl(u, down, now) }
        if down {
            if !self.remote { self.local_keys.insert(u); return false }
            if repeated && self.local_keys.contains(&u) { return false } // still held since before crossing
            self.local_keys.remove(&u); // a new press: its old release was never seen
            if !self.pad_keys.contains(&u) { self.pad_keys.push(u); self.ops.push_back(Op::Report(self.keyboard())) }
            return true;
        }
        if self.local_keys.remove(&u) { return false }
        if let Some(i) = self.pad_keys.iter().position(|k| *k == u) { self.pad_keys.remove(i); self.ops.push_back(Op::Report(self.keyboard())); return true }
        self.swallow_keys.remove(&u) || self.remote
    }

    /// Left Ctrl tapped three times on its own always returns.
    fn watch_ctrl(&mut self, u: u8, down: bool, now: f64) {
        if u != 0xE0 { self.ctrl_alone = false; self.ctrl_taps.clear(); return }
        if down { self.ctrl_alone = true; return }
        if !std::mem::take(&mut self.ctrl_alone) { return }
        self.ctrl_taps.retain(|t| now - t < 1.2); self.ctrl_taps.push(now);
        if self.ctrl_taps.len() >= 3 { self.ctrl_taps.clear(); self.leave(Why::CtrlTaps) }
    }

    fn mask(&self) -> u8 { self.pad_buttons.iter().filter(|b| **b < 5).fold(0, |m, b| m | 1 << b) }

    fn keyboard(&self) -> Report {
        let (mut mods, mut keys) = (0u8, vec![]);
        for u in &self.pad_keys {
            match *u {
                0xE3 if self.config.command_is_ctrl => mods |= 1,
                0xE7 if self.config.command_is_ctrl => mods |= 1 << 3,
                0xE0..=0xE7 => mods |= 1 << (u - 0xE0),
                k => if keys.len() < 6 { keys.push(k) },
            }
        }
        keys.resize(6, 0);
        Report { id: 1, bytes: [vec![mods, 0], keys].concat() }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Every step of the sessions recorded from the Mac version must give the same result here.
    #[test]
    fn behaves_like_the_mac_version() {
        let path = concat!(env!("CARGO_MANIFEST_DIR"), "/target/trace.txt");
        let trace = std::fs::read_to_string(path).expect("run build.sh, which records the trace first");
        let (mut e, mut n) = (Engine::default(), 0);
        let g = |v: f64| format!("{:.3}", if v == 0.0 { 0.0 } else { v });
        for (i, line) in trace.lines().enumerate() {
            let (input, want) = line.split_once('\t').unwrap();
            let mut w = input.split(' ');
            let kind = w.next().unwrap();
            let a: Vec<f64> = w.map(|s| s.parse().unwrap()).collect();
            let rects = |v: &[f64]| -> Vec<Rect> { v.chunks(4).map(|c| Rect { x: c[0], y: c[1], w: c[2], h: c[3] }).collect() };
            let (mut taken, mut sent, now) = (false, String::new(), *a.last().unwrap());
            match kind {
                "snap" => { let r = rects(&a); let s = layout::snap(&r[0], &r[1..]); assert_eq!(format!("{} {}", g(s.x), g(s.y)), want, "line {}: {input}", i + 1); continue }
                "new" => {
                    let r = rects(&a); e = Engine::default(); e.arrange(r[0], &r[1..]); e.set_available(true);
                    let got: Vec<String> = e.contacts().iter().map(|c| format!("{} {} {}", c.edge as u8, g(c.lo), g(c.hi))).collect();
                    assert_eq!(got.join(" "), want, "line {}", i + 1); continue
                }
                "m" => taken = e.handle(Input::Motion { dx: a[0], dy: a[1], x: a[2], y: a[3], dragging: a[4] != 0.0 }, now),
                "b" => taken = e.handle(Input::Button(a[0] as u8, a[1] != 0.0), now),
                "k" => taken = e.handle(Input::Key { usage: a[0] as u8, down: a[1] != 0.0, repeated: a[2] != 0.0 }, now),
                "s" => taken = e.handle(Input::Scroll { v: a[0], h: a[1] }, now),
                "a" => e.set_available(a[0] != 0.0),
                "l" => e.unlink(),
                "u" => e.unpark(),
                "p" => e.pump(now, |r| { if a[0] != 0.0 { sent += &format!(" {}:{}", r.id, r.bytes.iter().map(|b| format!("{b:02x}")).collect::<String>()) } a[0] != 0.0 }),
                _ => panic!("unknown step {kind}"),
            }
            let moves: String = e.take_changes().iter().map(|c| match c { Change::Entered => " E".into(), Change::Left { x, y, .. } => format!(" L {} {}", g(*x), g(*y)) }).collect();
            assert_eq!(format!("{} {}{moves}{sent}", taken as u8, e.remote() as u8), want, "line {}: {input}", i + 1);
            n += 1;
        }
        assert!(n > 50_000);
    }

    #[test]
    fn windows_key_stays_a_windows_key() {
        let mut e = Engine::default(); e.config.command_is_ctrl = false; e.pad_keys = vec![0xE3, 0x04];
        assert_eq!(e.keyboard().bytes, [8, 0, 4, 0, 0, 0, 0, 0]);
    }
}
