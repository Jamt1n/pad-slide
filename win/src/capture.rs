//! Takes the keyboard and mouse with low-level hooks, on a thread of its own: Windows silently drops a hook that answers
//! slowly, so nothing here waits for the disk, the window or Bluetooth. The callbacks only ask the engine.
use crate::state::*;
use padslide::engine::{Change, Input, Why};
use padslide::keys;
use std::cell::{Cell, RefCell};
use std::sync::atomic::{AtomicU32, Ordering::SeqCst};
use windows::core::w;
use windows::Win32::Foundation::*;
use windows::Win32::System::Threading::{GetCurrentThread, GetCurrentThreadId, SetThreadPriority, THREAD_PRIORITY_HIGHEST};
use windows::Win32::UI::Accessibility::{SetWinEventHook, HWINEVENTHOOK};
use windows::Win32::UI::Input::KeyboardAndMouse::*;
use windows::Win32::UI::WindowsAndMessaging::*;

thread_local! {
    static HOOKS: Cell<[Option<HHOOK>; 2]> = const { Cell::new([None; 2]) };
    static ODD_HERE: RefCell<Vec<(u32, u32)>> = const { RefCell::new(vec![]) }; // keys the tablet has no code for, now held on the PC
    static COVER: Cell<HWND> = const { Cell::new(HWND(std::ptr::null_mut())) }; // tiny window without a cursor, shown under the parked pointer
}
static THREAD: AtomicU32 = AtomicU32::new(0);
const SETTLE: u32 = WM_APP + 10;

/// Synthetic input is left alone, except in the test build, where it is the only input there is.
const TAKE_INJECTED: bool = cfg!(feature = "fake");

pub fn start(instance: HINSTANCE) {
    let instance = instance.0 as isize;
    std::thread::spawn(move || unsafe {
        let instance = HINSTANCE(instance as _);
        let _ = SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_HIGHEST);
        let class = WNDCLASSW { lpfnWndProc: Some(cover_proc), hInstance: instance, lpszClassName: w!("PadSlideCover"), ..Default::default() };
        RegisterClassW(&class);
        let cover = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_LAYERED, w!("PadSlideCover"), w!(""), WS_POPUP, 0, 0, 24, 24, None, None, Some(instance), None);
        if let Ok(c) = cover { let _ = SetLayeredWindowAttributes(c, COLORREF(0), 1, LWA_ALPHA); COVER.set(c) } else { log("no cover window; the cursor will stay visible") }
        hook();
        for e in [EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_DESKTOPSWITCH] { SetWinEventHook(e, e, None, Some(on_event), 0, 0, WINEVENT_OUTOFCONTEXT); }
        THREAD.store(GetCurrentThreadId(), SeqCst);
        let mut m = MSG::default();
        while GetMessageW(&mut m, None, 0, 0).as_bool() { if m.message == SETTLE { settle() } else { DispatchMessageW(&m); } }
        for h in HOOKS.get().into_iter().flatten() { let _ = UnhookWindowsHookEx(h); }
    });
}

fn post(message: u32) { unsafe { let _ = PostThreadMessageW(THREAD.load(SeqCst), message, WPARAM(0), LPARAM(0)); } }
pub fn stop() { post(WM_QUIT) }
/// The engine may have crossed for a reason outside this thread; only this thread moves the cursor.
pub fn check() { post(SETTLE) }

/// Newest first: hooking again puts this program ahead of ones that also take the keyboard, and replaces a hook Windows dropped.
/// The old hook goes last, so there is no moment without one.
fn hook() {
    let made = unsafe { [SetWindowsHookExW(WH_MOUSE_LL, Some(on_mouse), None, 0), SetWindowsHookExW(WH_KEYBOARD_LL, Some(on_key), None, 0)] };
    let mut hooks = HOOKS.get();
    for (old, new) in hooks.iter_mut().zip(made) {
        match new {
            Ok(h) => if let Some(h) = old.replace(h) { unsafe { let _ = UnhookWindowsHookEx(h); } },
            Err(e) => log(&format!("Windows refused a hook: {e}")),
        }
    }
    HOOKS.set(hooks);
}

unsafe extern "system" fn on_event(_: HWINEVENTHOOK, event: u32, _: HWND, _: i32, _: i32, _: u32, _: u32) {
    if event == EVENT_SYSTEM_DESKTOPSWITCH { leave("lock screen or a permission prompt") }
    hook();
}

pub fn leave(why: &str) {
    { let mut e = lock(&ENGINE); if e.remote() { log(&format!("leaving: {why}")) } e.leave(Why::Asked) }
    WAKE.notify_all();
    check();
}

/// Moves and hides the cursor for the crossings the engine decided on.
fn settle() {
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
    let (taken, early) = { let mut e = lock(&ENGINE); let t = e.handle(input, now()); (t, !t && !e.idle()) };
    settle();
    // Keys and clicks go out at once, and so does what prepares a crossing.
    if early || taken && !matches!(input, Input::Motion { .. } | Input::Scroll { .. }) { WAKE.notify_all() }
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
        // The extra Ctrl or Shift Windows makes up for AltGr and the keypad has a longer scan code.
        let usage = if e.scanCode > 0xFF { None } else { keys::usage(e.scanCode, e.flags.contains(LLKHF_EXTENDED)) };
        if e.flags.contains(LLKHF_INJECTED) && !TAKE_INJECTED { false }
        else if let Some(u) = usage {
            // Windows still has the state from before this event, and knows of releases that were not shown to this program.
            ask(Input::Key { usage: u, down, repeated: down && unsafe { GetAsyncKeyState(e.vkCode as i32) } < 0 })
        }
        else {
            let media = (VK_BROWSER_BACK.0..=VK_LAUNCH_APP2.0).contains(&(e.vkCode as u16)); // volume and media keys keep working on the PC
            let (key, take) = ((e.scanCode, e.vkCode), lock(&ENGINE).remote() && !media);
            ODD_HERE.with_borrow_mut(|held| {
                let here = held.iter().position(|k| *k == key);
                match (down, here) {
                    (true, None) => { if !take { held.push(key) } take }
                    (true, Some(_)) => false,
                    (false, Some(i)) => { held.remove(i); false } // pressed on the PC, so the PC gets the release
                    (false, None) => take,
                }
            })
        }
    };
    if taken { LRESULT(1) } else { unsafe { CallNextHookEx(None, code, what, data) } }
}
