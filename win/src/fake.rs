//! Stands in for Bluetooth when testing the rest: always "connected", and the reports go to the log.
use crate::state::*;
use padslide::words::Text;
use std::sync::atomic::Ordering::SeqCst;
use std::time::Duration;

pub fn start() {
    std::thread::spawn(|| {
        *lock(&HOSTS) = vec![("fake".into(), "Test tablet".into())];
        lock(&SETTINGS).device = "fake".into();
        READY.store(true, SeqCst);
        lock(&ENGINE).set_available(true);
        let status = std::env::var("PADSLIDE_STATUS").unwrap_or("Tablet connected (test build, no Bluetooth)".into());
        set_status(Text { en: status.clone().into(), zh: status.into() });
        while !QUIT.load(SeqCst) {
            std::thread::sleep(Duration::from_millis(10));
            let mut out = vec![];
            lock(&ENGINE).pump(now(), |r| { out.push(r); true });
            for r in out { log(&format!("report {} {:02x?}", r.id, r.bytes)) }
        }
    });
}
pub fn stop() {}
