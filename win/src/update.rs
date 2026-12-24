//! Asks GitHub for the newest release, once a day or when the user wants to know. The program has no signature that a new
//! version could be checked against, so it only opens the download page.
use crate::state::*;
use padslide::release;
use std::ffi::c_void;
use std::sync::Mutex;
use std::time::{Duration, Instant};
use windows::core::{w, Error, Result, HSTRING, PCWSTR};
use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
use windows::Win32::Networking::WinHttp::*;
use windows::Win32::UI::Shell::ShellExecuteW;
use windows::Win32::UI::WindowsAndMessaging::{PostMessageW, SW_SHOWNORMAL, WM_APP};

pub const WM_CHECKED: u32 = WM_APP + 4; // wparam: the user asked; lparam: GitHub answered
pub static FOUND: Mutex<Option<String>> = Mutex::new(None); // a version newer than this one

/// Without an answer, for example offline, it asks again after an hour.
pub fn start() {
    std::thread::spawn(|| {
        let mut checked: Option<Instant> = None;
        loop {
            if lock(&SETTINGS).updates && checked.is_none_or(|t| t.elapsed() > Duration::from_secs(86000)) && check(false) { checked = Some(Instant::now()) }
            std::thread::sleep(Duration::from_secs(3600));
        }
    });
}
pub fn ask() { std::thread::spawn(|| check(true)); }

pub fn open_page() { unsafe { ShellExecuteW(None, w!("open"), w!("https://github.com/Jamt1n/pad-slide/releases/latest"), None, None, SW_SHOWNORMAL); } }

fn check(asked: bool) -> bool {
    let answer = fetch();
    let latest = answer.as_ref().ok().and_then(|a| release::latest(a));
    match (&answer, latest) {
        (_, Some(v)) => log(&format!("update check: this is {VERSION}, the latest is {v}")),
        (Err(e), _) => log(&format!("update check: no answer, {} {:#010x}", e.message(), e.code().0)),
        (Ok(a), _) => log(&format!("update check: no version in {a}")),
    }
    if let Some(v) = latest { *lock(&FOUND) = release::newer(v, VERSION).then(|| v.into()) }
    let h = WINDOW.load(std::sync::atomic::Ordering::SeqCst);
    unsafe { let _ = PostMessageW(Some(HWND(h as _)), WM_CHECKED, WPARAM(asked as usize), LPARAM(latest.is_some() as isize)); }
    latest.is_some()
}

struct Handle(*mut c_void);
impl Drop for Handle { fn drop(&mut self) { unsafe { let _ = WinHttpCloseHandle(self.0); } } }
fn open(h: *mut c_void) -> Result<Handle> { if h.is_null() { Err(Error::from_thread()) } else { Ok(Handle(h)) } }

/// Where the address of the latest release leads. GitHub's API refuses more than 60 questions an hour from one network.
fn fetch() -> Result<String> {
    unsafe {
        let session = open(WinHttpOpen(&HSTRING::from(format!("PadSlide/{VERSION}")), WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, PCWSTR::null(), PCWSTR::null(), 0))?;
        let server = open(WinHttpConnect(session.0, w!("github.com"), INTERNET_DEFAULT_HTTPS_PORT, 0))?;
        let request = open(WinHttpOpenRequest(server.0, w!("HEAD"), w!("/Jamt1n/pad-slide/releases/latest"), PCWSTR::null(), PCWSTR::null(), std::ptr::null(), WINHTTP_FLAG_SECURE))?;
        WinHttpSendRequest(request.0, None, None, 0, 0, 0)?;
        WinHttpReceiveResponse(request.0, std::ptr::null_mut())?;
        let (mut url, mut bytes) = ([0u16; 1024], 2048u32);
        WinHttpQueryOption(request.0, WINHTTP_OPTION_URL, Some(url.as_mut_ptr() as _), &mut bytes)?;
        Ok(String::from_utf16_lossy(&url[..bytes as usize / 2]).trim_end_matches('\0').into())
    }
}
