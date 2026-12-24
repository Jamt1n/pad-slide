//! What the threads share: the engine, settings, link status and the log.
use padslide::engine::Engine;
use padslide::words::{self, Language, Text};
use std::collections::VecDeque;
use std::io::Write;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicIsize, AtomicU32, Ordering::SeqCst};
use std::sync::mpsc::{channel, Sender};
use std::sync::{Condvar, LazyLock, Mutex, MutexGuard};
use std::time::{Duration, Instant};
use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
use windows::Win32::UI::WindowsAndMessaging::{PostMessageW, WM_APP};

pub const VERSION: &str = env!("PADSLIDE_VERSION"); // from ../VERSION
pub static ENGINE: LazyLock<Mutex<Engine>> = LazyLock::new(Mutex::default);
pub static WAKE: Condvar = Condvar::new(); // with ENGINE: there is something to send
/// The name the tablet shows for this PC.
pub fn pc_name() -> String { std::env::var("COMPUTERNAME").unwrap_or_default() }
pub static READY: AtomicBool = AtomicBool::new(false); // the chosen tablet is connected and listening
pub static ENABLED: AtomicBool = AtomicBool::new(true);
pub static QUIT: AtomicBool = AtomicBool::new(false);
pub static INTERVAL_MS: AtomicU32 = AtomicU32::new(15); // Bluetooth connection interval
pub static STATUS: Mutex<Text> = Mutex::new(words::NOTHING);
pub static HOSTS: Mutex<Vec<(String, String)>> = Mutex::new(vec![]); // connected devices: id, name
pub static SETTINGS: LazyLock<Mutex<Settings>> = LazyLock::new(|| Mutex::new(Settings::load()));
pub static WINDOW: AtomicIsize = AtomicIsize::new(0);
pub const WM_STATE: u32 = WM_APP + 1; // status, hosts or crossing changed

static START: LazyLock<Instant> = LazyLock::new(Instant::now);
pub fn now() -> f64 { START.elapsed().as_secs_f64() + 10.0 }
pub fn lock<T>(m: &Mutex<T>) -> MutexGuard<'_, T> { m.lock().unwrap_or_else(|e| e.into_inner()) }
pub fn tell_window() { let h = WINDOW.load(SeqCst); if h != 0 { unsafe { let _ = PostMessageW(Some(HWND(h as _)), WM_STATE, WPARAM(0), LPARAM(0)); } } }
pub fn set_status(s: Text) { let mut now = lock(&STATUS); if *now != s { log(&format!("status: {}", s.en)); *now = s; drop(now); tell_window() } }

pub struct Settings { pub device: String, pub width: f64, pub height: f64, pub speed: f64, pub tile: Option<(f64, f64)>, pub language: Language, pub updates: bool }

impl Settings {
    fn path() -> PathBuf { PathBuf::from(std::env::var_os("APPDATA").unwrap_or_default()).join("PadSlide").join("settings.txt") }
    fn load() -> Settings {
        let mut s = Settings { device: String::new(), width: 1920.0, height: 1200.0, speed: 2.25, tile: None, language: Language::En, updates: true };
        let (mut x, mut y) = (None, None);
        for line in std::fs::read_to_string(Self::path()).unwrap_or_default().lines() {
            let Some((k, v)) = line.split_once('=') else { continue };
            let n = v.parse::<f64>().ok().filter(|n| n.is_finite());
            match (k, n) {
                ("device", _) => s.device = v.into(),
                ("language", _) => s.language = Language::parse(v),
                ("updates", _) => s.updates = v != "off",
                ("width", Some(n)) if n >= 320.0 => s.width = n,
                ("height", Some(n)) if n >= 320.0 => s.height = n,
                ("speed", Some(n)) if n > 0.0 => s.speed = n,
                ("tile_x", n) => x = n,
                ("tile_y", n) => y = n,
                _ => {}
            }
        }
        s.tile = x.zip(y);
        s
    }
    pub fn save(&self) {
        let tile = self.tile.map(|(x, y)| format!("tile_x={x}\ntile_y={y}\n")).unwrap_or_default();
        let text = format!("device={}\nwidth={}\nheight={}\nspeed={}\nlanguage={}\nupdates={}\n{tile}", self.device, self.width, self.height, self.speed, self.language.code(), if self.updates { "on" } else { "off" });
        let _ = std::fs::create_dir_all(Self::path().parent().unwrap());
        if let Err(e) = std::fs::write(Self::path(), text) { log(&format!("settings not saved: {e}")) }
    }
}

/// Connection and crossing events only, never what is typed.
pub static RECENT: Mutex<VecDeque<String>> = Mutex::new(VecDeque::new());
static WRITER: LazyLock<Sender<(String, Option<Sender<()>>)>> = LazyLock::new(|| {
    let (to, lines) = channel::<(String, Option<Sender<()>>)>();
    std::thread::spawn(move || for (line, done) in lines { write(&line); if let Some(d) = done { let _ = d.send(()); } });
    to
});
pub fn log(s: &str) { let _ = WRITER.send((remember(s), None)); } // the caller never waits for the disk
pub fn log_last(s: &str) { let (done, wait) = channel(); let _ = WRITER.send((remember(s), Some(done))); let _ = wait.recv_timeout(Duration::from_secs(1)); }

fn remember(s: &str) -> String {
    let t = unsafe { windows::Win32::System::SystemInformation::GetLocalTime() };
    let line = format!("{:02}-{:02} {:02}:{:02}:{:02}.{:03} {s}", t.wMonth, t.wDay, t.wHour, t.wMinute, t.wSecond, t.wMilliseconds);
    let mut recent = lock(&RECENT);
    if recent.len() >= 120 { recent.pop_front(); }
    recent.push_back(line.clone());
    line
}

fn write(line: &str) {
    let dir = PathBuf::from(std::env::var_os("LOCALAPPDATA").unwrap_or_default()).join("PadSlide");
    let (_, file) = (std::fs::create_dir_all(&dir), dir.join("padslide.log"));
    let fresh = std::fs::metadata(&file).is_ok_and(|m| m.len() > 1_000_000);
    if let Ok(mut f) = std::fs::OpenOptions::new().create(true).write(true).append(!fresh).truncate(fresh).open(file) { let _ = writeln!(f, "{line}"); }
}
