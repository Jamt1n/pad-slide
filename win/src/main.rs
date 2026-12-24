#![cfg_attr(not(test), windows_subsystem = "windows")]
#[cfg(windows)] mod app;
#[cfg(all(windows, not(feature = "fake")))] mod ble;
#[cfg(all(windows, feature = "fake"))] #[path = "fake.rs"] mod ble;
#[cfg(windows)] mod capture;
#[cfg(windows)] mod state;
#[cfg(windows)] mod update;

#[cfg(windows)] fn main() { app::run() }
#[cfg(not(windows))] fn main() { eprintln!("PadSlide for Windows; build it with build.sh") }
