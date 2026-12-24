//! Tray icon, arrangement window and start-up. Everything here runs on one thread.
use crate::{ble, capture, state::*, update};
use padslide::layout::{self, Rect, PIXELS_PER_POINT};
use padslide::words::{self, Language, Text};
use std::cell::{Cell, RefCell};
use std::sync::atomic::Ordering::SeqCst;
use windows::core::{w, HSTRING, PCWSTR};
use windows::Win32::Foundation::*;
use windows::Win32::Graphics::Gdi::*;
use windows::Win32::System::DataExchange::*;
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::Memory::*;
use windows::Win32::System::Registry::*;
use windows::Win32::System::Threading::*;
use windows::Win32::UI::HiDpi::*;
use windows::Win32::UI::Input::KeyboardAndMouse::{GetFocus, ReleaseCapture, SetCapture};
use windows::Win32::UI::Shell::*;
use windows::Win32::UI::WindowsAndMessaging::*;

const CLASS: PCWSTR = w!("PadSlideWindow");
const WM_TRAY: u32 = WM_APP + 2;
const WM_SHOW_AGAIN: u32 = WM_APP + 3; // a second copy was started
const DEVICES: i32 = 101;
const WIDTH: i32 = 102;
const HEIGHT: i32 = 103;
const TURN: i32 = 104;
const COPY: i32 = 105;
const STATUS_LINE: i32 = 106;
const HINT: i32 = 107;
const TABLET_LABEL: i32 = 108;
const RESOLUTION_LABEL: i32 = 109;
const RUN_KEY: PCWSTR = w!(r"Software\Microsoft\Windows\CurrentVersion\Run");

thread_local! {
    static DISPLAYS: RefCell<Vec<Rect>> = const { RefCell::new(vec![]) }; // the main one first
    static DRAG: Cell<Option<(Rect, f64, f64)>> = const { Cell::new(None) }; // tile while dragged, and where it was grabbed
    static SCALE: Cell<f64> = const { Cell::new(1.0) };                     // Windows display scaling (1.5 = 150 %)
    static TASKBAR: Cell<u32> = const { Cell::new(0) };
}

pub fn run() {
    unsafe {
        let _ = SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        let _one = CreateMutexW(None, false, w!("PadSlideRunning"));
        if GetLastError() == ERROR_ALREADY_EXISTS {
            if let Ok(h) = FindWindowW(CLASS, None) { let _ = AllowSetForegroundWindow(ASFW_ANY); let _ = PostMessageW(Some(h), WM_SHOW_AGAIN, WPARAM(0), LPARAM(0)); }
            return;
        }
        log(&format!("--- started {VERSION}"));
        // Windows 11 makes the timers of a program with no visible window coarse, which would make the pointer jerky.
        let exact = PROCESS_POWER_THROTTLING_STATE { Version: PROCESS_POWER_THROTTLING_CURRENT_VERSION, ControlMask: PROCESS_POWER_THROTTLING_IGNORE_TIMER_RESOLUTION, StateMask: 0 };
        let _ = SetProcessInformation(GetCurrentProcess(), ProcessPowerThrottling, &exact as *const _ as _, size_of_val(&exact) as u32);
        lock(&ENGINE).config.command_is_ctrl = false;
        let instance: HINSTANCE = GetModuleHandleW(None).unwrap().into();
        SCALE.set(GetDpiForSystem() as f64 / 96.0);
        let icon = LoadIconW(Some(instance), PCWSTR(1 as _)).unwrap_or_default();
        let class = WNDCLASSW { lpfnWndProc: Some(window_proc), hInstance: instance, lpszClassName: CLASS, hIcon: icon, hCursor: LoadCursorW(None, IDC_ARROW).unwrap_or_default(), hbrBackground: HBRUSH(GetStockObject(WHITE_BRUSH).0), ..Default::default() };
        RegisterClassW(&class);
        let style = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX | WS_CLIPCHILDREN;
        let mut r = RECT { left: 0, top: 0, right: px(640), bottom: px(470) };
        let _ = AdjustWindowRectExForDpi(&mut r, style, false, WINDOW_EX_STYLE(0), GetDpiForSystem());
        let (w_, h_) = (r.right - r.left, r.bottom - r.top);
        let at = ((GetSystemMetrics(SM_CXSCREEN) - w_) / 2, (GetSystemMetrics(SM_CYSCREEN) - h_) / 2);
        let h = CreateWindowExW(WINDOW_EX_STYLE(0), CLASS, w!("PadSlide"), style, at.0, at.1, w_, h_, None, None, Some(instance), None).expect("window");
        WINDOW.store(h.0 as isize, SeqCst);
        controls(h, instance);
        label(h);
        TASKBAR.set(RegisterWindowMessageW(w!("TaskbarCreated")));
        tray(h, NIM_ADD);
        arrange();
        refresh(h);
        capture::start(instance);
        ble::start();
        update::start();
        if !std::env::args().any(|a| a == "--hidden") { let _ = ShowWindow(h, SW_SHOW); let _ = SetForegroundWindow(h); }
        let mut m = MSG::default();
        while GetMessageW(&mut m, None, 0, 0).as_bool() {
            if !IsDialogMessageW(h, &m).as_bool() { let _ = TranslateMessage(&m); DispatchMessageW(&m); }
        }
        capture::leave("quit");
        capture::stop();
        std::thread::sleep(std::time::Duration::from_millis(120)); // let the last releases go out
        QUIT.store(true, SeqCst);
        ble::stop();
        tray(h, NIM_DELETE);
        log_last("stopped");
    }
}

fn px(v: i32) -> i32 { (v as f64 * SCALE.get()).round() as i32 }

// MARK: arrangement

/// Put the tablet at the saved place, or the nearest one that fits the displays present now.
fn arrange() {
    unsafe extern "system" fn each(m: HMONITOR, _: HDC, r: *mut RECT, _: LPARAM) -> windows::core::BOOL {
        let r = unsafe { *r };
        let d = Rect { x: r.left as f64, y: r.top as f64, w: (r.right - r.left) as f64, h: (r.bottom - r.top) as f64 };
        let mut i = MONITORINFO { cbSize: size_of::<MONITORINFO>() as u32, ..Default::default() };
        let main = unsafe { GetMonitorInfoW(m, &mut i) }.as_bool() && i.dwFlags & MONITORINFOF_PRIMARY != 0;
        DISPLAYS.with_borrow_mut(|v| if main { v.insert(0, d) } else { v.push(d) });
        true.into()
    }
    DISPLAYS.set(vec![]);
    unsafe { let _ = EnumDisplayMonitors(None, None, Some(each), LPARAM(0)); }
    let displays = DISPLAYS.with_borrow(|d| d.clone());
    let Some(main) = displays.first() else { return };
    let (s, k) = (lock(&SETTINGS), SCALE.get());
    let (tw, th) = ((s.width / PIXELS_PER_POINT * k).round(), (s.height / PIXELS_PER_POINT * k).round());
    let (x, y) = s.tile.unwrap_or((main.right(), main.y + (main.h - th) / 2.0));
    let tile = layout::snap(&Rect { x, y, w: tw, h: th }, &displays);
    let mut e = lock(&ENGINE);
    // The engine works in Windows pixels; the feel should not depend on the display scaling.
    e.config.speed = s.speed / k; e.config.width = s.width; e.config.height = s.height;
    e.config.push_to_enter = k; e.config.push_to_exit = 8.0 * k;
    e.arrange(tile, &displays);
    log(&format!("arranged: {displays:?} scale {k}, tablet {tile:?}, doors {:?}", e.contacts().iter().map(|c| (c.edge, c.lo as i32, c.hi as i32)).collect::<Vec<_>>()));
}

fn canvas() -> RECT { RECT { left: px(20), top: px(52), right: px(620), bottom: px(362) } }

/// Desktop → window: scale and offset, with room for the tile on every side so the picture does not jump while dragging.
fn view() -> (f64, f64, f64) {
    let (t, c) = (lock(&ENGINE).tile(), canvas());
    DISPLAYS.with_borrow(|d| {
        let (l, r) = (d.iter().map(|d| d.x).fold(f64::MAX, f64::min) - t.w, d.iter().map(|d| d.right()).fold(f64::MIN, f64::max) + t.w);
        let (u, b) = (d.iter().map(|d| d.y).fold(f64::MAX, f64::min) - t.h, d.iter().map(|d| d.bottom()).fold(f64::MIN, f64::max) + t.h);
        let k = ((c.right - c.left) as f64 / (r - l)).min((c.bottom - c.top) as f64 / (b - u));
        (k, (c.left + c.right) as f64 / 2.0 - k * (l + r) / 2.0, (c.top + c.bottom) as f64 / 2.0 - k * (u + b) / 2.0)
    })
}

fn paint(h: HWND) {
    unsafe {
        let mut ps = PAINTSTRUCT::default();
        let screen = BeginPaint(h, &mut ps);
        let c = canvas();
        let (dc, (w_, h_)) = (CreateCompatibleDC(Some(screen)), (c.right - c.left, c.bottom - c.top));
        let bmp = CreateCompatibleBitmap(screen, w_, h_);
        let old = SelectObject(dc, bmp.into());
        let _ = SetViewportOrgEx(dc, -c.left, -c.top, None);
        FillRect(dc, &c, HBRUSH(GetStockObject(WHITE_BRUSH).0));
        SetBkMode(dc, TRANSPARENT);
        let font = font();
        SelectObject(dc, font.into());
        let (k, ox, oy) = view();
        let map = |r: &Rect| RECT { left: (ox + k * r.x) as i32, top: (oy + k * r.y) as i32, right: (ox + k * r.right()) as i32, bottom: (oy + k * r.bottom()) as i32 };
        let block = |r: RECT, fill: u32, text: &str| {
            let (b, p) = (CreateSolidBrush(COLORREF(fill)), CreatePen(PS_SOLID, 1, COLORREF(0x00808080)));
            let keep = (SelectObject(dc, b.into()), SelectObject(dc, p.into()));
            let _ = RoundRect(dc, r.left + 1, r.top + 1, r.right - 1, r.bottom - 1, px(8), px(8));
            SelectObject(dc, keep.0); SelectObject(dc, keep.1);
            let _ = DeleteObject(b.into()); let _ = DeleteObject(p.into());
            let mut inner = RECT { left: r.left + px(4), right: r.right - px(4), ..r };
            DrawTextW(dc, &mut text.encode_utf16().collect::<Vec<_>>(), &mut inner, DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
        };
        let (displays, language) = (DISPLAYS.with_borrow(|d| d.clone()), language());
        for (i, d) in displays.iter().enumerate() { block(map(d), 0x00FFE3CE, words::display(i + 1, d.w, d.h).get(language)); }
        let tile = DRAG.get().map(|d| d.0).unwrap_or_else(|| lock(&ENGINE).tile());
        block(map(&tile), if DRAG.get().is_some() { 0x00B0B0B0 } else { 0x00D0D0D0 }, &device_name());
        let orange = CreateSolidBrush(COLORREF(0x00218CFF));
        for c in layout::contacts(&tile, &displays) {
            let (at, half) = (c.edge.position(&c.display), px(2));
            let r = if c.edge.vertical() { map(&Rect { x: at, y: c.lo, w: 0.0, h: c.hi - c.lo }) } else { map(&Rect { x: c.lo, y: at, w: c.hi - c.lo, h: 0.0 }) };
            FillRect(dc, &if c.edge.vertical() { RECT { left: r.left - half, right: r.left + half, ..r } } else { RECT { top: r.top - half, bottom: r.top + half, ..r } }, orange);
        }
        let _ = BitBlt(screen, c.left, c.top, w_, h_, Some(dc), c.left, c.top, SRCCOPY);
        SelectObject(dc, old);
        let _ = DeleteDC(dc); // first, because a font in use is not deleted
        for o in [orange.into(), HGDIOBJ::from(bmp), font.into()] { let _ = DeleteObject(o); }
        let _ = EndPaint(h, &ps);
    }
}

fn language() -> Language { lock(&SETTINGS).language }

fn device_name() -> String {
    let (id, language) = { let s = lock(&SETTINGS); (s.device.clone(), s.language) };
    lock(&HOSTS).iter().find(|h| h.0 == id).map(|h| h.1.clone()).filter(|n| !n.is_empty()).unwrap_or_else(|| words::TABLET.get(language).into())
}

fn mouse(h: HWND, m: u32, at: LPARAM) {
    let (x, y) = ((at.0 & 0xFFFF) as i16 as f64, (at.0 >> 16 & 0xFFFF) as i16 as f64);
    let (k, ox, oy) = view();
    let (x, y) = ((x - ox) / k, (y - oy) / k);
    match (m, DRAG.get()) {
        (WM_LBUTTONDOWN, _) => {
            let t = lock(&ENGINE).tile();
            if x >= t.x && x < t.right() && y >= t.y && y < t.bottom() { DRAG.set(Some((t, x - t.x, y - t.y))); unsafe { SetCapture(h); } }
        }
        (WM_MOUSEMOVE, Some((t, gx, gy))) => {
            let t = DISPLAYS.with_borrow(|d| layout::snap(&Rect { x: (x - gx).round(), y: (y - gy).round(), ..t }, d));
            DRAG.set(Some((t, gx, gy)));
        }
        (WM_LBUTTONUP, Some((t, ..))) => {
            DRAG.set(None);
            { let mut s = lock(&SETTINGS); s.tile = Some((t.x, t.y)); s.save() }
            unsafe { let _ = ReleaseCapture(); }
            arrange();
        }
        _ => return,
    }
    unsafe { let _ = InvalidateRect(Some(h), Some(&canvas()), false); }
}

// MARK: window

fn font() -> HFONT { unsafe { CreateFontW(-px(13), 0, 0, 0, 400, 0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY, 0, w!("Microsoft YaHei UI")) } }

fn controls(h: HWND, instance: HINSTANCE) {
    let font = font(); // kept as long as the program runs
    let make = |class: PCWSTR, text: &str, style: u32, (x, y, w_, h_): (i32, i32, i32, i32), id: i32| unsafe {
        let c = CreateWindowExW(if class == w!("EDIT") { WS_EX_CLIENTEDGE } else { WINDOW_EX_STYLE(0) }, class, &HSTRING::from(text), WS_CHILD | WS_VISIBLE | WINDOW_STYLE(style), px(x), px(y), px(w_), px(h_), Some(h), Some(HMENU(id as isize as _)), Some(instance), None);
        if let Ok(c) = c { SendMessageW(c, WM_SETFONT, Some(WPARAM(font.0 as usize)), Some(LPARAM(1))); }
    };
    let tab = WS_TABSTOP.0;
    make(w!("STATIC"), "", 0, (20, 14, 600, 36), HINT);
    make(w!("STATIC"), "", 0, (20, 382, 46, 22), TABLET_LABEL);
    make(w!("COMBOBOX"), "", tab | CBS_DROPDOWNLIST as u32 | WS_VSCROLL.0, (70, 378, 200, 200), DEVICES);
    make(w!("STATIC"), "", 0, (286, 382, 82, 22), RESOLUTION_LABEL);
    make(w!("EDIT"), "", tab | (ES_NUMBER | ES_RIGHT) as u32, (372, 379, 58, 25), WIDTH);
    make(w!("STATIC"), "×", 0, (436, 382, 14, 22), 0);
    make(w!("EDIT"), "", tab | (ES_NUMBER | ES_RIGHT) as u32, (452, 379, 58, 25), HEIGHT);
    make(w!("BUTTON"), "", tab, (524, 377, 96, 29), TURN);
    make(w!("STATIC"), "", 0, (20, 412, 450, 56), STATUS_LINE);
    make(w!("BUTTON"), "", tab, (480, 424, 140, 29), COPY);
}

/// The texts that change only with the language.
fn label(h: HWND) {
    let l = language();
    let set = |c: HWND, text: Text| unsafe { let _ = SetWindowTextW(c, &HSTRING::from(text.get(l))); };
    set(h, words::TITLE);
    for (id, text) in [(TABLET_LABEL, words::TABLET), (RESOLUTION_LABEL, words::RESOLUTION), (TURN, words::ROTATE), (COPY, words::COPY)] { set(item(h, id), text) }
}

fn item(h: HWND, id: i32) -> HWND { unsafe { GetDlgItem(Some(h), id).unwrap_or_default() } }
fn number(h: HWND, id: i32) -> f64 { unsafe { GetDlgItemInt(h, id, None, false) as f64 } }

/// Show the current state in the window and the tray.
fn refresh(h: HWND) {
    let status = lock(&STATUS).clone();
    let (hosts, device, width, height, l) = { let s = lock(&SETTINGS); (lock(&HOSTS).clone(), s.device.clone(), s.width, s.height, s.language) };
    unsafe {
        let _ = SetDlgItemTextW(h, HINT, &HSTRING::from(if status == words::waiting_to_pair(&pc_name()) { words::PAIR_FIRST } else { words::HINT }.get(l)));
        let _ = SetDlgItemTextW(h, STATUS_LINE, &HSTRING::from(if ENABLED.load(SeqCst) { status } else { words::PAUSED }.get(l)));
        let list = item(h, DEVICES);
        if SendMessageW(list, CB_GETDROPPEDSTATE, None, None).0 == 0 { // not while the user is choosing
            SendMessageW(list, CB_RESETCONTENT, None, None);
            let unnamed = words::UNNAMED;
            for (_, name) in &hosts { SendMessageW(list, CB_ADDSTRING, None, Some(LPARAM(HSTRING::from(if name.is_empty() { unnamed.get(l) } else { name }).as_ptr() as isize))); }
            if hosts.is_empty() { SendMessageW(list, CB_ADDSTRING, None, Some(LPARAM(HSTRING::from(words::NO_DEVICES.get(l)).as_ptr() as isize))); }
            SendMessageW(list, CB_SETCURSEL, Some(WPARAM(hosts.iter().position(|x| x.0 == device).unwrap_or(if hosts.is_empty() { 0 } else { usize::MAX }))), None);
        }
        for (id, v) in [(WIDTH, width), (HEIGHT, height)] { if number(h, id) != v && GetFocus() != item(h, id) { let _ = SetDlgItemInt(h, id, v as u32, false); } }
        let _ = InvalidateRect(Some(h), Some(&canvas()), false);
    }
    tray(h, NIM_MODIFY);
}

fn resize(h: HWND, width: f64, height: f64) {
    let (a, b) = { let s = lock(&SETTINGS); (s.width, s.height) };
    if (width, height) != (a, b) && (320.0..=10000.0).contains(&width) && (320.0..=10000.0).contains(&height) {
        capture::leave("size changed");
        { let mut s = lock(&SETTINGS); s.width = width; s.height = height; s.save() }
        lock(&ENGINE).unpark();
        arrange();
    }
    refresh(h);
}

unsafe extern "system" fn window_proc(h: HWND, m: u32, a: WPARAM, b: LPARAM) -> LRESULT {
    unsafe {
        match m {
            WM_PAINT => paint(h),
            WM_LBUTTONDOWN | WM_MOUSEMOVE | WM_LBUTTONUP => mouse(h, m, b),
            WM_CTLCOLORSTATIC => return LRESULT(GetStockObject(WHITE_BRUSH).0 as isize),
            WM_COMMAND => match ((a.0 & 0xFFFF) as i32, (a.0 >> 16) as u32) {
                (DEVICES, CBN_SELCHANGE) => {
                    let i = SendMessageW(item(h, DEVICES), CB_GETCURSEL, None, None).0;
                    let id = lock(&HOSTS).get(i as usize).map(|x| x.0.clone());
                    if let Some(id) = id { capture::leave("another tablet"); let mut s = lock(&SETTINGS); s.device = id; s.save() }
                }
                (WIDTH | HEIGHT, EN_KILLFOCUS) => resize(h, number(h, WIDTH), number(h, HEIGHT)),
                (TURN, BN_CLICKED) => resize(h, number(h, HEIGHT), number(h, WIDTH)),
                (COPY, BN_CLICKED) => copy(h),
                _ => {}
            },
            WM_STATE => { capture::check(); refresh(h) } // the link may have dropped while on the tablet
            WM_DISPLAYCHANGE => { capture::leave("displays changed"); arrange(); refresh(h) }
            WM_POWERBROADCAST if a.0 as u32 == PBT_APMSUSPEND => capture::leave("sleep"),
            WM_TRAY => match (b.0 & 0xFFFF) as u32 { WM_LBUTTONUP => show(h), WM_RBUTTONUP => menu(h), NIN_BALLOONUSERCLICK => update::open_page(), _ => {} },
            WM_SHOW_AGAIN => show(h),
            update::WM_CHECKED => checked(h, a.0 != 0, b.0 != 0),
            WM_CLOSE => { let _ = ShowWindow(h, SW_HIDE); } // stays in the tray: stopping the service makes Android need a manual reconnect
            WM_ENDSESSION if a.0 != 0 => { capture::leave("sign-out"); std::thread::sleep(std::time::Duration::from_millis(80)) }
            WM_DESTROY => PostQuitMessage(0),
            _ if m == TASKBAR.get() && m != 0 => tray(h, NIM_ADD),
            _ => return DefWindowProcW(h, m, a, b),
        }
    }
    LRESULT(0)
}

fn show(h: HWND) { arrange(); refresh(h); unsafe { let _ = ShowWindow(h, SW_SHOWNORMAL); let _ = SetForegroundWindow(h); } }

// MARK: tray

fn tray(h: HWND, what: NOTIFY_ICON_MESSAGE) {
    unsafe {
        let instance: HINSTANCE = GetModuleHandleW(None).unwrap().into();
        let mut d = NOTIFYICONDATAW { cbSize: size_of::<NOTIFYICONDATAW>() as u32, hWnd: h, uID: 1, uFlags: NIF_ICON | NIF_MESSAGE | NIF_TIP, uCallbackMessage: WM_TRAY, hIcon: LoadIconW(Some(instance), PCWSTR(1 as _)).unwrap_or_default(), ..Default::default() };
        let l = language();
        let mut tip: Vec<u16> = format!("PadSlide: {}", lock(&STATUS).get(l)).encode_utf16().take(120).collect();
        if tip.last().is_some_and(|c| (0xD800..0xDC00).contains(c)) { tip.pop(); } // never half a character
        d.szTip[..tip.len()].copy_from_slice(&tip);
        let _ = Shell_NotifyIconW(what, &d);
    }
}

/// GitHub answered, or did not. Unasked, a new version shows once per start as a notification.
fn checked(h: HWND, asked: bool, answered: bool) {
    thread_local! { static TOLD: RefCell<Option<String>> = const { RefCell::new(None) } }
    let (found, l) = (lock(&update::FOUND).clone(), language());
    unsafe {
        if asked {
            let (text, buttons) = match &found { _ if !answered => (words::CHECK_FAILED, MB_OK), None => (words::newest(VERSION), MB_OK), Some(v) => (words::available(v), MB_YESNO) };
            if MessageBoxW(Some(h), &HSTRING::from(text.get(l)), w!("PadSlide"), buttons | MB_SETFOREGROUND) == IDYES { update::open_page() }
        } else if let Some(v) = &found && TOLD.with_borrow(|t| t != &found) {
            let mut d = NOTIFYICONDATAW { cbSize: size_of::<NOTIFYICONDATAW>() as u32, hWnd: h, uID: 1, uFlags: NIF_INFO, ..Default::default() };
            for (to, text) in [(&mut d.szInfoTitle[..], "PadSlide"), (&mut d.szInfo[..], words::click_to_download(v).get(l))] { for (a, b) in to.iter_mut().zip(text.encode_utf16()) { *a = b } }
            let _ = Shell_NotifyIconW(NIM_MODIFY, &d);
        }
    }
    if found.is_some() { TOLD.set(found) }
}

fn menu(h: HWND) {
    unsafe {
        let Ok(m) = CreatePopupMenu() else { return };
        let add = |id: usize, text: &str, on: bool, live: bool| { let _ = AppendMenuW(m, MF_STRING | if on { MF_CHECKED } else { MF_UNCHECKED } | if live { MF_ENABLED } else { MF_GRAYED }, id, &HSTRING::from(text)); };
        let line = || { let _ = AppendMenuW(m, MF_SEPARATOR, 0, None); };
        let (speed, l) = { let s = lock(&SETTINGS); (s.speed, s.language) };
        let status = lock(&STATUS).clone();
        add(0, status.get(l), false, false); line();
        add(1, words::ENABLE.get(l), ENABLED.load(SeqCst), true);
        add(2, words::ARRANGE.get(l), false, true); line();
        for (i, (name, v)) in SPEEDS.iter().enumerate() { add(10 + i, words::pointer_speed(name).get(l), speed == *v, true) }
        line();
        if let Ok(sub) = CreatePopupMenu() {
            for (i, x) in Language::ALL.into_iter().enumerate() { let _ = AppendMenuW(sub, MF_STRING | if x == l { MF_CHECKED } else { MF_UNCHECKED }, 20 + i, &HSTRING::from(x.name())); }
            let _ = AppendMenuW(m, MF_POPUP, sub.0 as usize, &HSTRING::from(words::LANGUAGE.get(l))); // destroyed with the menu
        }
        let found = lock(&update::FOUND).clone();
        add(5, found.as_ref().map_or(words::CHECK_NOW, |v| words::download(v)).get(l), false, true);
        add(6, words::CHECK_DAILY.get(l), lock(&SETTINGS).updates, true);
        add(3, words::START_WITH_WINDOWS.get(l), starts_at_login(), true);
        add(0, words::STUCK.get(l), false, false);
        add(4, words::QUIT.get(l), false, true);
        let mut p = POINT::default();
        let _ = GetCursorPos(&mut p);
        let _ = SetForegroundWindow(h); // or the menu would not close when clicking elsewhere
        let picked = TrackPopupMenu(m, TPM_RETURNCMD | TPM_RIGHTBUTTON, p.x, p.y, None, h, None).0 as usize;
        let _ = DestroyMenu(m);
        match picked {
            1 => { let on = !ENABLED.fetch_xor(true, SeqCst); lock(&ENGINE).set_available(on && READY.load(SeqCst)); capture::check(); refresh(h) }
            2 => show(h),
            3 => set_login(!starts_at_login()),
            4 => { let _ = DestroyWindow(h); }
            5 => if found.is_some() { update::open_page() } else { update::ask() },
            6 => { let mut s = lock(&SETTINGS); s.updates = !s.updates; s.save() }
            10..=12 => { { let mut s = lock(&SETTINGS); s.speed = SPEEDS[picked - 10].1; s.save() } arrange() }
            20..=21 => { { let mut s = lock(&SETTINGS); s.language = Language::ALL[picked - 20]; s.save() } label(h); refresh(h) }
            _ => {}
        }
    }
}
const SPEEDS: [(Text, f64); 3] = [(words::SLOW, 1.6), (words::MEDIUM, 2.25), (words::FAST, 3.0)];

fn starts_at_login() -> bool { unsafe { RegGetValueW(HKEY_CURRENT_USER, RUN_KEY, w!("PadSlide"), RRF_RT_REG_SZ, None, None, None) == ERROR_SUCCESS } }
fn set_login(on: bool) {
    let r = unsafe {
        if !on { RegDeleteKeyValueW(HKEY_CURRENT_USER, RUN_KEY, w!("PadSlide")) } else {
            let line: Vec<u16> = format!("\"{}\" --hidden\0", std::env::current_exe().unwrap_or_default().display()).encode_utf16().collect();
            RegSetKeyValueW(HKEY_CURRENT_USER, RUN_KEY, w!("PadSlide"), REG_SZ.0, Some(line.as_ptr() as _), (line.len() * 2) as u32)
        }
    };
    log(&format!("start at login {on}: {r:?}"));
}

/// Everything needed to see from afar why it does not work. Goes to the clipboard only.
fn copy(h: HWND) {
    let read = |key: PCWSTR, name: PCWSTR| { let (mut b, mut n) = ([0u16; 64], 128u32); let r = unsafe { RegGetValueW(HKEY_LOCAL_MACHINE, key, name, RRF_RT_REG_SZ, None, Some(b.as_mut_ptr() as _), Some(&mut n)) }; if r == ERROR_SUCCESS { String::from_utf16_lossy(&b[..(n as usize / 2).saturating_sub(1)]) } else { "?".into() } };
    let build = read(w!(r"SOFTWARE\Microsoft\Windows NT\CurrentVersion"), w!("CurrentBuildNumber"));
    let (mut v, mut n) = (1u32, 4u32);
    let blocked = unsafe { RegGetValueW(HKEY_LOCAL_MACHINE, w!(r"SOFTWARE\Policies\Microsoft\Bluetooth"), w!("AllowAdvertising"), RRF_RT_REG_DWORD, None, Some(&mut v as *mut _ as _), Some(&mut n)) } == ERROR_SUCCESS && v == 0;
    let lines: Vec<String> = lock(&RECENT).iter().cloned().collect();
    let text = format!("PadSlide {} · Windows build {build} · Bluetooth advertising blocked by policy: {}\r\nStatus: {}\r\n{}\r\n", VERSION, if blocked { "yes" } else { "no" }, lock(&STATUS).en, lines.join("\r\n"));
    let wide: Vec<u16> = text.encode_utf16().chain([0]).collect();
    unsafe {
        if OpenClipboard(Some(h)).is_err() { return }
        let _ = EmptyClipboard();
        if let Ok(g) = GlobalAlloc(GMEM_MOVEABLE, wide.len() * 2) {
            let p = GlobalLock(g) as *mut u16;
            if !p.is_null() { std::ptr::copy_nonoverlapping(wide.as_ptr(), p, wide.len()); let _ = GlobalUnlock(g); let _ = SetClipboardData(13, Some(HANDLE(g.0))); }
        }
        let _ = CloseClipboard();
        let _ = SetDlgItemTextW(h, STATUS_LINE, &HSTRING::from(words::COPIED.get(language())));
    }
}

