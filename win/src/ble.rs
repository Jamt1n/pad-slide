//! Makes this PC a Bluetooth LE keyboard and mouse (HID over GATT). The service layout follows BlueShare (Apache-2.0,
//! github.com/giagar5/BlueShare), which works with Android 16 tablets; pacing and link checks follow windows-ble-hid (MIT).
use crate::state::*;
use padslide::engine::Report;
use padslide::words::{self, Text};
use std::sync::atomic::Ordering::SeqCst;
use std::sync::mpsc::channel;
use std::sync::Mutex;
use std::time::{Duration, Instant};
use windows::core::{Error, Result, RuntimeType, GUID, HSTRING};
use windows::Devices::Bluetooth::GenericAttributeProfile::*;
use windows::Devices::Bluetooth::{BluetoothAdapter, BluetoothConnectionStatus, BluetoothError, BluetoothLEDevice};
use windows::Devices::Radios::RadioState;
use windows::Foundation::{IAsyncOperation, TypedEventHandler};
use windows::Storage::Streams::{DataReader, DataWriter, IBuffer};
use windows::Win32::Foundation::ERROR_TIMEOUT;
use windows::Win32::Media::{timeBeginPeriod, timeEndPeriod};
use windows::Win32::System::WinRT::{RoInitialize, RO_INIT_MULTITHREADED};

const REPORT_MAP: &[u8] = &[
    // Report 1: keyboard (modifiers, reserved, 6 keys) + LED output
    0x05, 0x01, 0x09, 0x06, 0xA1, 0x01, 0x85, 0x01, 0x05, 0x07, 0x19, 0xE0, 0x29, 0xE7, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x08, 0x81, 0x02, 0x95, 0x01, 0x75, 0x08, 0x81, 0x01,
    0x05, 0x08, 0x19, 0x01, 0x29, 0x05, 0x95, 0x05, 0x75, 0x01, 0x91, 0x02, 0x95, 0x01, 0x75, 0x03, 0x91, 0x01, 0x05, 0x07, 0x19, 0x00, 0x29, 0xE7, 0x15, 0x00, 0x26, 0xE7, 0x00, 0x95, 0x06, 0x75, 0x08, 0x81, 0x00, 0xC0,
    // Report 2: relative mouse (5 buttons, X/Y int16, wheel, horizontal pan)
    0x05, 0x01, 0x09, 0x02, 0xA1, 0x01, 0x85, 0x02, 0x09, 0x01, 0xA1, 0x00, 0x05, 0x09, 0x19, 0x01, 0x29, 0x05, 0x15, 0x00, 0x25, 0x01, 0x95, 0x05, 0x75, 0x01, 0x81, 0x02, 0x95, 0x01, 0x75, 0x03, 0x81, 0x01,
    0x05, 0x01, 0x09, 0x30, 0x09, 0x31, 0x16, 0x01, 0x80, 0x26, 0xFF, 0x7F, 0x75, 0x10, 0x95, 0x02, 0x81, 0x06, 0x09, 0x38, 0x15, 0x81, 0x25, 0x7F, 0x75, 0x08, 0x95, 0x01, 0x81, 0x06,
    0x05, 0x0C, 0x0A, 0x38, 0x02, 0x15, 0x81, 0x25, 0x7F, 0x75, 0x08, 0x95, 0x01, 0x81, 0x06, 0xC0, 0xC0,
];

fn uuid(short: u16) -> GUID { GUID::from_u128((short as u128) << 96 | 0x0000_1000_8000_00805f9b34fb) }
fn buffer(b: &[u8]) -> Result<IBuffer> { let w = DataWriter::new()?; w.WriteBytes(b)?; w.DetachBuffer() }

/// What the window shows. A `windows` error cannot carry the text: it passes through the system, which may drop it.
struct Fail(Text);
impl From<Error> for Fail { fn from(e: Error) -> Self { Fail(words::bluetooth_error(&e.message(), e.code().0)) } }
fn ok(what: impl FnOnce(&str) -> Text, e: BluetoothError) -> std::result::Result<(), Fail> { if e == BluetoothError::Success { Ok(()) } else { Err(Fail(what(&format!("{e:?}")))) } }

struct Link { provider: GattServiceProvider, keyboard: GattLocalCharacteristic, mouse: GattLocalCharacteristic }
static LINK: Mutex<Option<Link>> = Mutex::new(None);

pub fn start() {
    std::thread::spawn(|| { unsafe { let _ = RoInitialize(RO_INIT_MULTITHREADED); } watch() });
    std::thread::spawn(|| { unsafe { let _ = RoInitialize(RO_INIT_MULTITHREADED); } send_loop() });
}

pub fn stop() { if let Some(l) = lock(&LINK).take() { let _ = l.provider.StopAdvertising(); } }

/// Offers the service, then follows who is connected.
fn watch() {
    let (mut state, mut failed) = (Watch::default(), 0);
    while !QUIT.load(SeqCst) {
        if lock(&LINK).is_none() {
            match check_adapter().and_then(|_| publish()) {
                Ok(link) => *lock(&LINK) = Some(link),
                Err(Fail(why)) => { set_status(why); std::thread::sleep(Duration::from_secs(3)); continue }
            }
        }
        match state.follow() {
            Ok(()) => failed = 0,
            // Once may be chance. After that the link counts as lost, or the keyboard would stay with a tablet that is gone.
            Err(e) => { failed += 1; if failed >= 2 { set_ready(false); set_status(Fail::from(e).0) } }
        }
        std::thread::sleep(Duration::from_millis(500));
    }
}

/// Waits, but not forever: a call to a tablet that has walked away may never come back.
fn wait<T: RuntimeType + Send + 'static>(op: IAsyncOperation<T>, seconds: u64) -> Result<T> {
    let (done, result) = channel();
    op.when(move |r| { let _ = done.send(r); })?;
    result.recv_timeout(Duration::from_secs(seconds)).unwrap_or_else(|_| { let _ = op.Cancel(); Err(ERROR_TIMEOUT.to_hresult().into()) })
}
fn find(id: &str) -> Result<BluetoothLEDevice> { wait(BluetoothLEDevice::FromIdAsync(&HSTRING::from(id))?, 3) }

static ADAPTER: Mutex<String> = Mutex::new(String::new());
fn check_adapter() -> std::result::Result<(), Fail> {
    let say = |s| Err(Fail(s));
    let Ok(adapter) = BluetoothAdapter::GetDefaultAsync().and_then(|a| wait(a, 10)) else { return say(words::NO_BLUETOOTH) };
    let radio = adapter.GetRadioAsync().and_then(|r| wait(r, 10)).and_then(|r| r.State());
    let (le, peripheral) = (adapter.IsLowEnergySupported().unwrap_or(false), adapter.IsPeripheralRoleSupported().unwrap_or(false));
    let found = format!("adapter: radio {radio:?}, low energy {le}, peripheral role {peripheral}");
    { let mut last = lock(&ADAPTER); if *last != found { log(&found); *last = found } }
    if radio.is_ok_and(|s| s != RadioState::On) { return say(words::BLUETOOTH_OFF) }
    if !peripheral { return say(words::NO_PERIPHERAL) }
    Ok(())
}

fn publish() -> std::result::Result<Link, Fail> {
    let made = wait(GattServiceProvider::CreateAsync(uuid(0x1812))?, 10)?;
    ok(words::cannot_publish, made.Error()?)?;
    let provider = made.ServiceProvider()?;
    let service = provider.Service()?;
    let (r, w, n) = (GattCharacteristicProperties::Read, GattCharacteristicProperties::WriteWithoutResponse, GattCharacteristicProperties::Notify);
    let (plain, safe) = (GattProtectionLevel::Plain, GattProtectionLevel::EncryptionRequired);
    add(&service, 0x2A4A, r, plain, &[0x11, 0x01, 0x00, 0x02], true, None)?; // HID information
    add(&service, 0x2A4B, r, safe, REPORT_MAP, true, None)?;
    add(&service, 0x2A4C, w, safe, &[0], false, None)?; // control point
    add(&service, 0x2A4E, r | w, safe, &[1], false, None)?; // protocol mode: report
    let keyboard = add(&service, 0x2A4D, r | n, safe, &[0; 8], false, Some([1, 1]))?;
    add(&service, 0x2A4D, r | w | GattCharacteristicProperties::Write, safe, &[0], false, Some([1, 2]))?; // lock lights
    let mouse = add(&service, 0x2A4D, r | n, safe, &[0; 7], false, Some([2, 1]))?;
    provider.AdvertisementStatusChanged(&TypedEventHandler::<GattServiceProvider, GattServiceProviderAdvertisementStatusChangedEventArgs>::new(|_, a| {
        if let Some(a) = a.as_ref() { log(&format!("advertising: {:?} ({:?})", a.Status()?, a.Error()?)) }
        Ok(())
    }))?;
    advertise(&provider)?;
    log("service published");
    Ok(Link { provider, keyboard, mouse })
}

fn advertise(p: &GattServiceProvider) -> Result<()> {
    let a = GattServiceProviderAdvertisingParameters::new()?;
    a.SetIsConnectable(true)?;
    a.SetIsDiscoverable(true)?; // needed even for bonded devices, or advertising does not start
    p.StartAdvertisingWithParameters(&a)
}

/// `reference` is the report ID and type (1 input, 2 output) that Android looks for on each report.
fn add(service: &GattLocalService, id: u16, props: GattCharacteristicProperties, level: GattProtectionLevel, value: &'static [u8], fixed: bool, reference: Option<[u8; 2]>) -> std::result::Result<GattLocalCharacteristic, Fail> {
    let p = GattLocalCharacteristicParameters::new()?;
    p.SetCharacteristicProperties(props)?;
    p.SetReadProtectionLevel(level)?;
    p.SetWriteProtectionLevel(level)?;
    if fixed { p.SetStaticValue(&buffer(value)?)? }
    let made = wait(service.CreateCharacteristicAsync(uuid(id), &p)?, 10)?;
    ok(|e| words::cannot_create_part(id, e), made.Error()?)?;
    let c = made.Characteristic()?;
    if !fixed {
        c.ReadRequested(&TypedEventHandler::<GattLocalCharacteristic, GattReadRequestedEventArgs>::new(move |_, a| {
            let Some(a) = a.as_ref() else { return Ok(()) };
            let hold = a.GetDeferral()?;
            let r = a.GetRequestAsync().and_then(|r| r.join()).and_then(|r| r.RespondWithValue(&buffer(value)?));
            hold.Complete()?;
            r
        }))?;
        c.WriteRequested(&TypedEventHandler::<GattLocalCharacteristic, GattWriteRequestedEventArgs>::new(move |_, a| {
            let Some(a) = a.as_ref() else { return Ok(()) };
            let hold = a.GetDeferral()?;
            let r = a.GetRequestAsync().and_then(|r| r.join()).and_then(|r| {
                let v = r.Value()?; let mut b = vec![0; v.Length()? as usize]; DataReader::FromBuffer(&v)?.ReadBytes(&mut b)?;
                log(&format!("tablet wrote {id:#x}: {b:02x?}"));
                if r.Option()? == GattWriteOption::WriteWithResponse { r.Respond()? }
                Ok(())
            });
            hold.Complete()?;
            r
        }))?;
    }
    if let Some(reference) = reference {
        let d = GattLocalDescriptorParameters::new()?;
        d.SetReadProtectionLevel(level)?;
        d.SetStaticValue(&buffer(&reference)?)?;
        ok(words::cannot_create_descriptor, wait(c.CreateDescriptorAsync(uuid(0x2908), &d)?, 10)?.Error()?)?;
    }
    Ok(c)
}

fn clients(c: &GattLocalCharacteristic) -> Result<Vec<(String, GattSubscribedClient)>> {
    c.SubscribedClients()?.into_iter().map(|s| Ok((s.Session()?.DeviceId()?.Id()?.to_string_lossy(), s))).collect()
}

#[derive(Default)]
struct Watch { device: Option<BluetoothLEDevice>, device_id: String, silent: u32, restarts: u32 }

impl Watch {
    /// Windows keeps listing a device after it walked away, so the link itself is checked too.
    fn follow(&mut self) -> Result<()> {
        let (keyboard, mouse, provider) = { let l = lock(&LINK); let Some(l) = l.as_ref() else { return Ok(()) }; (l.keyboard.clone(), l.mouse.clone(), l.provider.clone()) };
        let state = provider.AdvertisementStatus()?;
        let on = matches!(state, GattServiceProviderAdvertisementStatus::Started | GattServiceProviderAdvertisementStatus::StartedWithoutAllAdvertisementData);
        let trouble = if on { self.restarts = 0; None } else { check_adapter().err().map(|e| e.0) }; // such as Bluetooth turned off meanwhile
        self.silent = if on || trouble.is_some() { 0 } else { self.silent + 1 };
        if self.silent >= 6 {
            self.silent = 0; self.restarts += 1;
            log(&format!("advertising is {state:?}, starting it again"));
            if let Err(e) = advertise(&provider) { log(&format!("advertising did not start: {e}")) }
        }
        // Last resort, because Android may ask to connect by hand after the service was made anew.
        if self.restarts >= 5 && !READY.load(SeqCst) { log("making the service anew"); stop(); *self = Watch::default(); return Ok(()) }

        let typing: Vec<String> = clients(&keyboard)?.into_iter().map(|c| c.0).collect();
        let both: Vec<String> = clients(&mouse)?.into_iter().map(|c| c.0).filter(|id| typing.contains(id)).collect();
        let known: Vec<String> = lock(&HOSTS).iter().map(|h| h.0.clone()).collect();
        if known != both {
            let named = both.iter().map(|id| (id.clone(), find(id).and_then(|d| d.Name()).map(|n| n.to_string_lossy()).unwrap_or_default())).collect::<Vec<_>>();
            log(&format!("listening devices: {named:?}"));
            *lock(&HOSTS) = named;
            tell_window();
        }
        // The first device that pairs is the one that gets the keystrokes; the window can pick another.
        let mut chosen = lock(&SETTINGS).device.clone();
        if chosen.is_empty() && let Some(first) = both.first() { chosen = first.clone(); let mut s = lock(&SETTINGS); s.device = first.clone(); s.save() }
        if chosen != self.device_id || (self.device.is_none() && both.contains(&chosen)) {
            self.device = if chosen.is_empty() { None } else { find(&chosen).ok() };
            self.device_id = chosen.clone();
        }
        let up = trouble.is_none() && self.device.as_ref().is_some_and(|d| d.ConnectionStatus().is_ok_and(|s| s == BluetoothConnectionStatus::Connected));
        if up && let Some(d) = self.device.as_ref() && let Ok(units) = d.GetConnectionParameters().and_then(|p| p.ConnectionInterval()) { // Windows 11 only
            let ms = (units as f64 * 1.25).round() as u32;
            if INTERVAL_MS.swap(ms, SeqCst) != ms { log(&format!("connection interval {ms} ms")) }
        }
        set_ready(up && both.contains(&chosen));
        let pc = std::env::var("COMPUTERNAME").unwrap_or_default();
        set_status(if READY.load(SeqCst) { words::CONNECTED }
            else if let Some(why) = trouble { why }
            else if !on { words::STARTING }
            else if chosen.is_empty() { words::waiting_to_pair(&pc) }
            else { words::waiting_to_reconnect(&pc) });
        Ok(())
    }
}

pub fn set_ready(ready: bool) {
    if READY.swap(ready, SeqCst) == ready { return }
    log(if ready { "tablet ready" } else { "tablet gone" });
    { let mut e = lock(&ENGINE); if !ready { e.unlink() } e.set_available(ready && ENABLED.load(SeqCst)) }
    WAKE.notify_all();
    tell_window();
}

/// Sends what the engine has, at most once per connection interval; keys and clicks wake it at once.
fn send_loop() {
    while !QUIT.load(SeqCst) {
        let engine = lock(&ENGINE);
        if engine.idle() || !READY.load(SeqCst) { drop(WAKE.wait_timeout(engine, Duration::from_millis(500))); continue }
        drop(engine);
        unsafe { timeBeginPeriod(1); }
        loop {
            let begun = Instant::now();
            let mut out = vec![];
            { let mut e = lock(&ENGINE); if e.idle() || !READY.load(SeqCst) { break } e.pump(now(), |r| { out.push(r); true }) }
            for r in &out { deliver(r) }
            let gap = Duration::from_millis(INTERVAL_MS.load(SeqCst).clamp(8, 40) as u64);
            if let Some(rest) = gap.checked_sub(begun.elapsed()) { drop(WAKE.wait_timeout(lock(&ENGINE), rest)) }
        }
        unsafe { timeEndPeriod(1); }
    }
}

/// A lost key release would leave the key held on the tablet, so a report Windows did not deliver is sent again.
fn deliver(r: &Report) {
    for attempt in 1..=6 {
        match notify(r) {
            Ok(GattCommunicationStatus::Success) => return,
            other => log(&format!("report {} not delivered, try {attempt}: {other:?}", r.id)),
        }
        if !READY.load(SeqCst) { return }
        std::thread::sleep(Duration::from_millis(15 * attempt));
    }
}

fn notify(r: &Report) -> Result<GattCommunicationStatus> {
    let c = { let l = lock(&LINK); let l = l.as_ref().ok_or_else(Error::empty)?; if r.id == 1 { l.keyboard.clone() } else { l.mouse.clone() } };
    let chosen = lock(&SETTINGS).device.clone();
    let (_, client) = clients(&c)?.into_iter().find(|(id, _)| *id == chosen).ok_or_else(Error::empty)?;
    wait(c.NotifyValueForSubscribedClientAsync(&buffer(&r.bytes)?, &client)?, 1)?.Status()
}
