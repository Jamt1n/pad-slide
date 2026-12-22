//! Stands in for Bluetooth when testing the rest: always "connected", and the reports go to the log.
use crate::state::*;
use std::sync::atomic::Ordering::SeqCst;
use std::time::Duration;

pub fn start() {
    std::thread::spawn(|| {
        *lock(&HOSTS) = vec![("fake".into(), "测试平板".into())];
        lock(&SETTINGS).device = "fake".into();
        READY.store(true, SeqCst);
        lock(&ENGINE).set_available(true);
        set_status(std::env::var("PADSLIDE_STATUS").unwrap_or("平板已连接（测试版，没有用蓝牙）".into()));
        while !QUIT.load(SeqCst) {
            std::thread::sleep(Duration::from_millis(10));
            let mut out = vec![];
            lock(&ENGINE).pump(now(), |r| { out.push(r); true });
            for r in out { log(&format!("report {} {:02x?}", r.id, r.bytes)) }
        }
    });
}
pub fn stop() {}
