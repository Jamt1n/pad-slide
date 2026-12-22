//! Takes the keyboard and mouse with low-level hooks. Runs on the window thread; the callbacks only ask the engine.
use crate::state::*;
use padslide::engine::{Change, Input, Why};
use padslide::keys;
use std::cell::{Cell, RefCell};
use windows::core::w;
use windows::Win32::Foundation::*;
use windows::Win32::UI::Accessibility::{SetWinEventHook, HWINEVENTHOOK};
use windows::Win32::UI::Input::KeyboardAndMouse::*;
use windows::Win32::UI::WindowsAndMessaging::*;

thread_local! {
    static HOOKS: RefCell<Vec<HHOOK>> = const { RefCell::new(vec![]) };
    static DOWN: RefCell<[bool; 256]> = const { RefCell::new([false; 256]) };   // to tell a repeat from a new press
    static COVER: Cell<HWND> = const { Cell::new(HWND(std::ptr::null_mut())) }; // tiny window without a cursor, shown under the parked pointer
}
/// Synthetic input is left alone, except in the test build, where it is the only input there is.
const TAKE_INJECTED: bool = cfg!(feature = "fake");

pub fn start(instance: HINSTANCE) {
    unsafe {
        let class = WNDCLASSW { lpfnWndProc: Some(cover_proc), hInstance: instance, lpszClassName: w!("PadSlideCover"), ..Default::default() };
        RegisterClassW(&class);
        let cover = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_LAYERED, w!("PadSlideCover"), w!(""), WS_POPUP, 0, 0, 24, 24, None, None, Some(instance), None);
        if let Ok(c) = cover { let _ = SetLayeredWindowAttributes(c, COLORREF(0), 1, LWA_ALPHA); COVER.set(c) } else { log("no cover window; the cursor will stay visible") }
        hook();
        for e in [EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_DESKTOPSWITCH] { SetWinEventHook(e, e, None, Some(on_event), 0, 0, WINEVENT_OUTOFCONTEXT); }
    }
}

pub fn stop() { HOOKS.with_borrow_mut(|h| for h in h.drain(..) { unsafe { let _ = UnhookWindowsHookEx(h); } }) }

/// Newest first: hooking again puts this program ahead of ones that also take the keyboard, and replaces a hook Windows dropped.
fn hook() {
    stop();
    let made = unsafe { [SetWindowsHookExW(WH_MOUSE_LL, Some(on_mouse), None, 0), SetWindowsHookExW(WH_KEYBOARD_LL, Some(on_key), None, 0)] };
    for h in made { match h { Ok(h) => HOOKS.with_borrow_mut(|v| v.push(h)), Err(e) => log(&format!("Windows refused a hook: {e}")) } }
}

unsafe extern "system" fn on_event(_: HWINEVENTHOOK, event: u32, _: HWND, _: i32, _: i32, _: u32, _: u32) {
    if event == EVENT_SYSTEM_DESKTOPSWITCH { leave("lock screen or a permission prompt"); DOWN.set([false; 256]) } // releases there are never seen here
    hook();
}

pub fn leave(why: &str) {
    if lock(&ENGINE).remote() { log(&format!("leaving: {why}")) }
    lock(&ENGINE).leave(Why::Asked);
    settle();
}

/// Moves and hides the cursor for the crossings the engine decided on.
pub fn settle() {
    let changes = lock(&ENGINE).take_changes();
    if changes.is_empty() { return }
    for c in changes {
        unsafe {
            match c {
                Change::Entered => {
                    log("to tablet");
                    let (x, y) = (GetSystemMetrics(SM_CXSCREEN) / 2, GetSystemMetrics(SM_CYSCREEN) / 2);
                    let _ = SetWindowPos(COVER.get(), Some(HWND_TOPMOST), x - 12, y - 12, 24, 24, SWP_NOACTIVATE | SWP_SHOWWINDOW);
                    let _ = SetCursorPos(x, y);
                }
                Change::Left { x, y, why } => {
                    log(&format!("to PC: {why:?}"));
                    let _ = SetCursorPos(x as i32, y as i32);
                    let _ = ShowWindow(COVER.get(), SW_HIDE);
                }
            }
        }
    }
    WAKE.notify_all();
    tell_window();
}

unsafe extern "system" fn cover_proc(h: HWND, m: u32, a: WPARAM, b: LPARAM) -> LRESULT {
    if m == WM_SETCURSOR { unsafe { SetCursor(None); } return LRESULT(1) }
    unsafe { DefWindowProcW(h, m, a, b) }
}

fn ask(input: Input) -> bool {
    let taken = lock(&ENGINE).handle(input, now());
    settle();
    if taken && !matches!(input, Input::Motion { .. } | Input::Scroll { .. }) { WAKE.notify_all() } // keys and clicks go out at once
    taken
}

unsafe extern "system" fn on_mouse(code: i32, what: WPARAM, data: LPARAM) -> LRESULT {
    let taken = code == HC_ACTION as i32 && unsafe {
        let e = &*(data.0 as *const MSLLHOOKSTRUCT);
        if e.flags & LLMHF_INJECTED != 0 && !TAKE_INJECTED { false } else {
            let high = (e.mouseData >> 16) as u16;
            let notches = |sign: f64| sign * high as i16 as f64 / 120.0 * lock(&ENGINE).config.units_per_notch;
            match what.0 as u32 {
                WM_MOUSEMOVE => {
                    // The hook reports where the pointer would go, even past the screen edge; the pointer itself has not moved yet.
                    let mut p = POINT::default();
                    let _ = GetCursorPos(&mut p);
                    let held = [VK_LBUTTON, VK_RBUTTON, VK_MBUTTON, VK_XBUTTON1, VK_XBUTTON2].iter().any(|k| GetAsyncKeyState(k.0 as i32) < 0);
                    ask(Input::Motion { dx: (e.pt.x - p.x) as f64, dy: (e.pt.y - p.y) as f64, x: p.x as f64, y: p.y as f64, dragging: held })
                }
                WM_LBUTTONDOWN => ask(Input::Button(0, true)), WM_LBUTTONUP => ask(Input::Button(0, false)),
                WM_RBUTTONDOWN => ask(Input::Button(1, true)), WM_RBUTTONUP => ask(Input::Button(1, false)),
                WM_MBUTTONDOWN => ask(Input::Button(2, true)), WM_MBUTTONUP => ask(Input::Button(2, false)),
                WM_XBUTTONDOWN => ask(Input::Button(2 + high as u8, true)), WM_XBUTTONUP => ask(Input::Button(2 + high as u8, false)),
                WM_MOUSEWHEEL => { let v = notches(1.0); ask(Input::Scroll { v, h: 0.0 }) }
                WM_MOUSEHWHEEL => { let h = notches(1.0); ask(Input::Scroll { v: 0.0, h }) }
                _ => false,
            }
        }
    };
    if taken { LRESULT(1) } else { unsafe { CallNextHookEx(None, code, what, data) } }
}

unsafe extern "system" fn on_key(code: i32, what: WPARAM, data: LPARAM) -> LRESULT {
    let taken = code == HC_ACTION as i32 && {
        let e = unsafe { &*(data.0 as *const KBDLLHOOKSTRUCT) };
        let down = !e.flags.contains(LLKHF_UP);
        if e.flags.contains(LLKHF_INJECTED) && !TAKE_INJECTED { false }
        else if e.scanCode > 0xFF { lock(&ENGINE).remote() } // the extra Ctrl or Shift Windows makes up for AltGr and the keypad
        else if let Some(u) = keys::usage(e.scanCode, e.flags.contains(LLKHF_EXTENDED)) {
            let repeated = DOWN.with_borrow_mut(|d| std::mem::replace(&mut d[u as usize], down)) && down;
            ask(Input::Key { usage: u, down, repeated })
        }
        else { lock(&ENGINE).remote() && !(VK_BROWSER_BACK.0..=VK_LAUNCH_APP2.0).contains(&(e.vkCode as u16)) } // volume and media keys keep working on the PC
    };
    if taken { LRESULT(1) } else { unsafe { CallNextHookEx(None, code, what, data) } }
}
