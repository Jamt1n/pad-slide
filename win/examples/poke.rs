//! Test helper: plays input into Windows and reports what happened. poke "move 20 0 10" "key 65" "pos" "shot out.bmp" …
#[cfg(not(windows))] fn main() {}
#[cfg(windows)]
fn main() {
    use windows::core::w;
    use windows::Win32::Foundation::*;
    use windows::Win32::Graphics::Gdi::*;
    use windows::Win32::Storage::Xps::{PrintWindow, PRINT_WINDOW_FLAGS};
    use windows::Win32::UI::Input::KeyboardAndMouse::*;
    use windows::Win32::UI::WindowsAndMessaging::*;
    let mouse = |dx, dy, data: i32, f| unsafe { SendInput(&[INPUT { r#type: INPUT_MOUSE, Anonymous: INPUT_0 { mi: MOUSEINPUT { dx, dy, mouseData: data as u32, dwFlags: f, ..Default::default() } } }], size_of::<INPUT>() as i32) };
    let key = |vk: u16, f| unsafe { SendInput(&[INPUT { r#type: INPUT_KEYBOARD, Anonymous: INPUT_0 { ki: KEYBDINPUT { wVk: VIRTUAL_KEY(vk), wScan: MapVirtualKeyW(vk as u32, MAPVK_VK_TO_VSC) as u16, dwFlags: f, ..Default::default() } } }], size_of::<INPUT>() as i32) };
    let rest = |ms| std::thread::sleep(std::time::Duration::from_millis(ms));
    for arg in std::env::args().skip(1) {
        let a: Vec<&str> = arg.split(' ').collect();
        let n = |i: usize| a.get(i).and_then(|s| s.parse::<i32>().ok()).unwrap_or(1);
        unsafe {
            match a[0] {
                "to" => { let _ = SetCursorPos(n(1), n(2)); }
                "move" => for _ in 0..n(3) { mouse(n(1), n(2), 0, MOUSEEVENTF_MOVE); rest(12) },
                "click" => { mouse(0, 0, 0, MOUSEEVENTF_LEFTDOWN); rest(20); mouse(0, 0, 0, MOUSEEVENTF_LEFTUP); }
                "down" => { mouse(0, 0, 0, MOUSEEVENTF_LEFTDOWN); }
                "up" => { mouse(0, 0, 0, MOUSEEVENTF_LEFTUP); }
                "wheel" => { mouse(0, 0, n(1), MOUSEEVENTF_WHEEL); }
                "key" => { key(n(1) as u16, KEYBD_EVENT_FLAGS(0)); rest(20); key(n(1) as u16, KEYEVENTF_KEYUP); }
                "hold" => { key(n(1) as u16, KEYBD_EVENT_FLAGS(0)); }
                "let" => { key(n(1) as u16, KEYEVENTF_KEYUP); }
                "wait" => rest(n(1) as u64),
                "pos" => { let mut p = POINT::default(); let _ = GetCursorPos(&mut p); println!("pointer {} {}, A held {}", p.x, p.y, GetAsyncKeyState(65) < 0) }
                "screen" => println!("screen {}x{}", GetSystemMetrics(SM_CXSCREEN), GetSystemMetrics(SM_CYSCREEN)),
                "client" => { let h = FindWindowW(w!("PadSlideWindow"), None).unwrap(); let mut p = POINT { x: n(1), y: n(2) }; let _ = ClientToScreen(h, &mut p); let _ = SetCursorPos(p.x, p.y); }
                "press" => { let h = FindWindowW(w!("PadSlideWindow"), None).unwrap(); SendMessageW(GetDlgItem(Some(h), n(1)).unwrap(), BM_CLICK, None, None); }
                "quit" => { let h = FindWindowW(w!("PadSlideWindow"), None).unwrap(); let _ = PostMessageW(Some(h), WM_DESTROY, WPARAM(0), LPARAM(0)); }
                "shot" => {
                    let h = FindWindowW(w!("PadSlideWindow"), None).unwrap();
                    let mut r = RECT::default(); let _ = GetWindowRect(h, &mut r);
                    let (wide, high, screen) = (r.right - r.left, r.bottom - r.top, GetDC(None));
                    let (dc, bmp) = (CreateCompatibleDC(Some(screen)), CreateCompatibleBitmap(screen, wide, high));
                    SelectObject(dc, bmp.into());
                    println!("print {}", PrintWindow(h, dc, PRINT_WINDOW_FLAGS(0)).as_bool());
                    let mut i = BITMAPINFO { bmiHeader: BITMAPINFOHEADER { biSize: 40, biWidth: wide, biHeight: high, biPlanes: 1, biBitCount: 32, ..Default::default() }, ..Default::default() };
                    let mut px = vec![0u8; (wide * high * 4) as usize];
                    GetDIBits(dc, bmp, 0, high as u32, Some(px.as_mut_ptr() as _), &mut i, DIB_RGB_COLORS);
                    let mut f = b"BM".to_vec();
                    f.extend((54 + px.len() as u32).to_le_bytes()); f.extend([0; 4]); f.extend(54u32.to_le_bytes());
                    f.extend(40u32.to_le_bytes()); f.extend(wide.to_le_bytes()); f.extend(high.to_le_bytes()); f.extend([1, 0, 32, 0]); f.extend([0; 24]); f.extend(px);
                    std::fs::write(a[1], f).unwrap();
                }
                x => panic!("unknown {x}"),
            }
        }
        rest(40);
    }
}
