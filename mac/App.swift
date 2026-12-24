// System side: event tap, cursor, menu bar. The decisions are in Core.swift, the Bluetooth link in BTLink.m.
import Carbon.HIToolbox
import Cocoa
import CoreBluetooth
import ServiceManagement

func log(_ s: String) {                           // connection and crossing events only, never what is typed
    let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm:ss.SSS"
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/PadSlide.log")
    let data = Data("\(f.string(from: Date())) \(s)\n".utf8)
    if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(data); try? h.close() } else { try? data.write(to: url) }
}

/// Hides and freezes the Mac's cursor while the tablet is being controlled, with the window server calls Universal Control makes.
final class Cursor {
    private var parked = false
    private let connection: Int32, override: Override?, reveal: Reveal?
    private typealias Override = @convention(c) (Int32, Bool) -> Int32
    private typealias Reveal = @convention(c) (Int32) -> Int32

    init() {
        func find<T>(_ name: String, _: T.Type) -> T? { dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: T.self) } }
        connection = find("CGSMainConnectionID", (@convention(c) () -> Int32).self)?() ?? 0
        _ = find("CGSSetConnectionProperty", (@convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32).self)?(connection, connection, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
        // Otherwise the cursor does not move for a quarter of a second after it is put back.
        _ = find("CGSSetLocalEventsSuppressionInterval", (@convention(c) (Int32, Double) -> Int32).self)?(connection, 0)
        override = find("CGSSetDockCursorOverride", Override.self); reveal = find("CGSForceShowCursor", Reveal.self)
    }
    func park() {
        guard !parked else { return }; parked = true
        CGAssociateMouseAndMouseCursorPosition(0)
        _ = override?(connection, true)           // without it, whether the cursor hides depends on the app in front
        CGDisplayHideCursor(CGMainDisplayID())
    }
    func restore(to p: CGPoint) {
        guard parked else { return }; parked = false
        CGWarpMouseCursorPosition(p); CGAssociateMouseAndMouseCursorPosition(1)
        CGDisplayShowCursor(CGMainDisplayID())
        _ = reveal?(connection)                   // a text field had hidden it until the next movement, and that movement went to the tablet
        _ = override?(connection, false)
    }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate, CBCentralManagerDelegate {
    private let defaults = UserDefaults.standard
    private var engine = Engine(), cursor = Cursor()
    private var link: BTLink!, bluetooth: CBCentralManager!, linkStarted = false
    private var tap: CFMachPort?, sender: DispatchSourceTimer?, activity: NSObjectProtocol?
    private var item: NSStatusItem!, signals: [DispatchSourceSignal] = []
    private var screens: [Screen] = [], window: ArrangeWindow?, guide: SetupWindow?
    private lazy var updater = Updater { [weak self] in self?.refresh() }
    private var greeted = false, askedAccessibility = false, findable = false, macName = ""
    private var elsewhere = false, sharedEdge = false   // Universal Control has the pointer on another Mac or iPad; it took it at the tablet's edge
    private var reports = 0                       // sent since the pointer went over; the log compares with what the radio sent
    private var enabled = true, note: Text?, permissions = "", sawKey = false
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    func applicationDidFinishLaunching(_: Notification) {
        log("--- started \(updater.version)")
        defaults.register(defaults: ["device": "", "width": 1920.0, "height": 1200.0, "speed": 2.25, "pointsPerNotch": 40.0, "pushToEnter": 1.0, "pushToExit": 8.0, "language": "en", "checkForUpdates": true])
        Language.current = .from(defaults.string(forKey: "language"))
        loadConfig(); arrange()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.menu = NSMenu(); item.menu!.delegate = self
        link = BTLink(deviceName: defaults.string(forKey: "device")!)
        link.log = { log($0) }
        link.onReadyChange = { [weak self] ready in guard let self else { return }; if !ready { self.engine.unlink() }; self.refresh() }
        if CBManager.authorization != .notDetermined { startBluetooth() }   // otherwise macOS would ask before the user knows why
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.leave("displays changed"); self?.arrange() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.leave("displays asleep") }
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.leave("screen locked") }
        for s in [SIGTERM, SIGINT] { signal(s, SIG_IGN); let src = DispatchSource.makeSignalSource(signal: s, queue: .main); src.setEventHandler { NSApp.terminate(nil) }; src.resume(); signals.append(src) }
        var token: Int32 = 0
        notify_register_dispatch("user.uid.\(getuid()).com.apple.universalcontrol.inputstate", &token, .main) { [weak self] t in self?.universalControl(t) }
        universalControl(token)
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.watch() }
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.lookForUpdate() }
        refresh(); greet(); lookForUpdate()
    }
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool { if setup.needed { showSetup() } else { showArrangement() }; return false }

    func applicationWillTerminate(_: Notification) { leave("quit"); finish(); setFindable(false); link.stop(); log("stopped") }

    private func startBluetooth() { if bluetooth == nil { bluetooth = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionShowPowerAlertKey: false]) } }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        log("bluetooth state \(c.state.rawValue), permission \(CBManager.authorization.rawValue)")
        if c.state == .poweredOn, !linkStarted { linkStarted = true; macName = BTLink.macName(); link.start() }
        watch(); greet()
    }

    // MARK: - Set-up

    private var setup: Setup {
        let radio: Setup.Bluetooth = switch CBManager.authorization {
        case .notDetermined: .ask
        case .denied, .restricted: .refused
        default: switch bluetooth?.state { case .poweredOn: .on; case .poweredOff: .off; case .unsupported: .missing; case .unauthorized: .refused; default: .starting }
        }
        return Setup(bluetooth: radio, accessibility: AXIsProcessTrusted(), tablet: link.ready ? .linked : defaults.string(forKey: "device")!.isEmpty ? .none : .away, macName: macName)
    }

    /// Once per start: whatever the user has to do next opens by itself.
    private func greet() {
        let s = setup
        guard !greeted, s.bluetooth != .starting else { return }
        greeted = true
        if s.needed { showSetup() } else if defaults.object(forKey: "tileX") == nil { showArrangement() }
    }

    private func showSetup() {
        if guide == nil {
            let g = SetupWindow(); guide = g
            g.act = { [weak self] in self?.perform($0) }
            g.pickDevice = { [weak self] in self?.pickDevice($0) }
            g.pickLanguage = { [weak self] in self?.use($0) }
            g.arrange = { [weak self] in self?.showArrangement() }
        }
        updateGuide(); guide!.show(); watch()
    }

    private func updateGuide() { let s = setup; guide?.update(s, paired: pairedNames, chosen: defaults.string(forKey: "device")!) }
    private var pairedNames: [String] { linkStarted ? link.pairedNames() : [] }   // asking earlier would bring up macOS's Bluetooth question

    private func perform(_ a: Setup.Action) {
        let pane: String
        switch a {
        case .askBluetooth: startBluetooth(); return
        case .bluetoothPrivacy: pane = "com.apple.preference.security?Privacy_Bluetooth"
        case .bluetooth: pane = "com.apple.BluetoothSettings"
        case .accessibility:                      // macOS's question puts PadSlide in the list and has its own button to the settings
            if !askedAccessibility { askedAccessibility = true; AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary); return }
            pane = "com.apple.preference.security?Privacy_Accessibility"
        }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:" + pane)!)
    }

    private func pickDevice(_ name: String) {
        guard name != defaults.string(forKey: "device") else { return }
        leave("another tablet"); finish(); defaults.set(name, forKey: "device"); link.useDevice(name); updateWindow(); updateGuide()
    }

    private func setFindable(_ on: Bool) { guard on != findable else { return }; findable = on; BTLink.setFindable(on); log(on ? "this Mac can be found, for pairing" : "this Mac can no longer be found") }

    // MARK: - State

    private func loadConfig() {
        engine.config.width = max(320, defaults.double(forKey: "width")); engine.config.height = max(320, defaults.double(forKey: "height"))
        engine.config.speed = defaults.double(forKey: "speed"); engine.config.pointsPerNotch = max(1, defaults.double(forKey: "pointsPerNotch"))
        engine.config.pushToEnter = defaults.double(forKey: "pushToEnter"); engine.config.pushToExit = defaults.double(forKey: "pushToExit")
    }

    /// Put the tablet at the saved place, or the nearest one that fits the displays present now. The saved place is kept,
    /// so a display that comes back finds the tablet where it was.
    private func arrange() {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &n)
        let names = Dictionary(NSScreen.screens.map { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0, $0.localizedName) }, uniquingKeysWith: { a, _ in a })
        screens = ids.prefix(Int(n)).map { Screen(frame: CGDisplayBounds($0), name: names[$0] ?? Words.display.now, main: CGDisplayIsMain($0) != 0) }
        guard let first = screens.first(where: \.main) ?? screens.first else { return }
        let size = Layout.tile(width: engine.config.width, height: engine.config.height), saved = defaults.object(forKey: "tileX") != nil
        let origin = saved ? CGPoint(x: defaults.double(forKey: "tileX"), y: defaults.double(forKey: "tileY")) : CGPoint(x: first.frame.maxX, y: first.frame.midY - size.height / 2)
        engine.arrange(tile: Layout.snap(CGRect(origin: origin, size: size), screens.map(\.frame)), displays: screens.map(\.frame))
        window?.view.screens = screens; window?.view.tile = engine.tile
    }

    private func showArrangement() {
        if window == nil {
            let w = ArrangeWindow(); window = w
            w.view.moved = { [weak self] r in guard let self else { return }; self.defaults.set(r.minX, forKey: "tileX"); self.defaults.set(r.minY, forKey: "tileY"); self.sharedEdge = false; self.arrange(); log("arranged: \(self.engine.contacts.map { "\($0.edge) \(Int($0.lo))-\(Int($0.hi))" })") }
            w.pickDevice = { [weak self] in self?.pickDevice($0) }
            w.resized = { [weak self] a, b in guard let self else { return }; self.leave("size changed"); self.defaults.set(a, forKey: "width"); self.defaults.set(b, forKey: "height"); self.engine.unpark(); self.loadConfig(); self.arrange(); self.updateWindow() }
        }
        arrange(); updateWindow(); window!.show()
    }

    private var statusText: String { (note ?? (!enabled ? Words.paused : link.ready ? sharedEdge ? Words.sharedEdge : Words.connected : defaults.string(forKey: "device")!.isEmpty ? Words.chooseFirst : Words.waiting)).now }
    private func updateWindow() {
        window?.update(names: pairedNames, device: defaults.string(forKey: "device")!, width: engine.config.width, height: engine.config.height, status: statusText)
    }

    /// Twice a second: start the tap once allowed, and never let keys leak into a password field.
    private func watch() {
        let allowed = "accessibility \(AXIsProcessTrusted()), input monitoring \(CGPreflightListenEventAccess())"
        if allowed != permissions { permissions = allowed; log(allowed) }
        if tap == nil, AXIsProcessTrusted() { startTap() }
        let secure = IsSecureEventInputEnabled()
        if secure, engine.remote { leave("password field") }
        let s = setup, radio: Text? = switch s.bluetooth { case .off: Words.bluetoothOff; case .ask, .refused: Words.noBluetooth; case .missing: Words.bluetoothMissing; default: nil }
        let text = radio ?? (tap == nil ? Words.noPermission : secure ? Words.passwordField : nil)
        if text != note { note = text; refresh() }
        if window?.visible == true { updateWindow() }
        if guide?.visible == true { updateGuide() }
        setFindable(guide?.visible == true && s.pairing)
    }

    /// Two apps must never move one mouse at the same time, so the tablet waits while Universal Control has it.
    private func universalControl(_ token: Int32) {
        var state: UInt64 = 0
        guard notify_get_state(token, &state) == 0, (state & 2 != 0) != elsewhere else { return }
        elsewhere.toggle(); log(elsewhere ? "Universal Control took the pointer" : "Universal Control gave the pointer back")
        if elsewhere {
            if let p = CGEvent(source: nil)?.location, engine.contacts.contains(where: { $0.touches(p.x, p.y) }) { sharedEdge = true; log("it uses the same edge as the tablet") }
            leave("Universal Control")
        }
        refresh()
    }

    private func refresh() {
        engine.available = link.ready && enabled && tap != nil && note == nil && !elsewhere
        settle()
        let symbol = engine.remote ? "cursorarrow.rays" : "ipad.landscape"
        item.button?.image = icon(symbol, dot: updater.state != .none)
        item.button?.appearsDisabled = !engine.available
    }

    /// The dot says that a new version is waiting in the menu.
    private func icon(_ name: String, dot: Bool) -> NSImage? {
        guard let i = NSImage(systemSymbolName: name, accessibilityDescription: "PadSlide"), dot else { return NSImage(systemSymbolName: name, accessibilityDescription: "PadSlide") }
        let size = NSSize(width: i.size.width + 4, height: i.size.height + 3)
        let all = NSImage(size: size, flipped: false) { _ in
            i.draw(in: NSRect(origin: .zero, size: i.size))
            NSBezierPath(ovalIn: NSRect(x: size.width - 6, y: size.height - 6, width: 6, height: 6)).fill(); return true
        }
        all.isTemplate = true; all.accessibilityDescription = "PadSlide"; return all
    }

    private func leave(_ why: String) { engine.leave(why, at: now); settle() }

    /// Apply crossings the engine decided on, and run the sender while there is something to send.
    private func settle() {
        var changed = false
        let at = CGEvent(source: nil)?.location ?? .zero
        for c in engine.takeChanges() {
            changed = true
            switch c {
            case let .entered(edge): log(String(format: "to tablet: %@ edge at (%.0f, %.0f), aiming for (%.0f, %.0f)", "\(edge)", at.x, at.y, engine.pad.x, engine.pad.y)); cursor.park()
            case let .left(x, y, why): log("to Mac: \(why)"); cursor.restore(to: CGPoint(x: x, y: y))
            }
        }
        if !engine.idle, sender == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "controlling the tablet")
            let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
            t.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .microseconds(500))
            t.setEventHandler { [weak self] in self?.pump() }; t.resume(); sender = t
        }
        if changed { DispatchQueue.main.async { self.refresh() } }
    }

    private func pump() {
        if link.ready { engine.pump(at: now) { r in let ok = link.sendReport(r.id, bytes: r.bytes, length: UInt(r.bytes.count)); if ok { reports += 1 }; return ok } }
        if let p = engine.takePlaced() { log(String(format: "placed: sent (%d, %d), %.0f ms after the corner", p.x, p.y, p.rest * 1000)) }
        if engine.idle, reports > 0 { log(reports == 1 ? "ready for a crossing" : "the tablet's pointer is in its corner, \(reports) reports in all"); reports = 0 }
        if engine.idle || (!engine.remote && !link.ready) { sender?.cancel(); sender = nil; if let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil } }
    }

    /// Before the link closes: send what is left, which takes one report every few milliseconds.
    private func finish() {
        let end = now + 0.1
        while link.ready, !engine.idle, now < end { pump(); RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.007)) }
    }

    // MARK: - Event tap

    private func startTap() {
        let callback: CGEventTapCallBack = { _, type, event, me in
            let app = Unmanaged<App>.fromOpaque(me!).takeUnretainedValue()
            return app.receive(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: CGEventMask.max, callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { log("macOS refused the event tap"); return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true); log("keyboard and mouse capture ready"); refresh()
    }

    private func receive(_ type: CGEventType, _ e: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { log("tap was disabled (\(type.rawValue)); re-enabled"); leave("macOS paused the event tap"); if let tap { CGEvent.tapEnable(tap: tap, enable: true) }; return false }
        if type == .keyDown, !sawKey { sawKey = true; log("keyboard events are arriving") }
        guard let input = decode(type, e) else { return false }
        let swallow = engine.handle(input, at: now)
        settle()
        if engine.remote, swallow { switch input { case .motion, .scroll, .other: break; default: pump() } }   // keys and clicks go out at once
        return swallow
    }

    private func decode(_ type: CGEventType, _ e: CGEvent) -> Input? {
        switch type {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            return .motion(dx: e.getDoubleValueField(.mouseEventDeltaX), dy: e.getDoubleValueField(.mouseEventDeltaY), x: e.location.x, y: e.location.y, dragging: type != .mouseMoved)
        case .leftMouseDown: return .button(0, down: true)
        case .leftMouseUp: return .button(0, down: false)
        case .rightMouseDown: return .button(1, down: true)
        case .rightMouseUp: return .button(1, down: false)
        case .otherMouseDown: return .button(Int(e.getIntegerValueField(.mouseEventButtonNumber)), down: true)
        case .otherMouseUp: return .button(Int(e.getIntegerValueField(.mouseEventButtonNumber)), down: false)
        case .keyDown, .keyUp:
            guard let u = keyUsages[e.getIntegerValueField(.keyboardEventKeycode)] else { return engine.remote ? .other : nil }
            return .key(u, down: type == .keyDown, repeated: e.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        case .flagsChanged:
            let code = e.getIntegerValueField(.keyboardEventKeycode)
            // Bit of that specific key in the event flags (NX_DEVICE…KEYMASK).
            let bits: [Int64: UInt64] = [0x3B: 0x1, 0x38: 0x2, 0x3C: 0x4, 0x37: 0x8, 0x36: 0x10, 0x3A: 0x20, 0x3D: 0x40, 0x3E: 0x2000]
            guard let u = keyUsages[code], let bit = bits[code] else { return engine.remote ? .other : nil }   // Caps Lock and Fn stay out of it
            return .key(u, down: e.flags.rawValue & bit != 0, repeated: false)
        case .scrollWheel:
            let smooth = e.getIntegerValueField(.scrollWheelEventIsContinuous) != 0, notch = engine.config.pointsPerNotch
            let v = smooth ? e.getDoubleValueField(.scrollWheelEventPointDeltaAxis1) : Double(e.getIntegerValueField(.scrollWheelEventDeltaAxis1)) * notch
            let h = smooth ? e.getDoubleValueField(.scrollWheelEventPointDeltaAxis2) : Double(e.getIntegerValueField(.scrollWheelEventDeltaAxis2)) * notch
            return .scroll(v: v, h: -h)
        default:
            return [18, 19, 20, 29, 30, 31, 32, 33, 34, 37].contains(type.rawValue) ? .other : nil              // trackpad and Mission Control gestures
        }
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector?, on: Bool = false, value: Any? = nil, to m: NSMenu? = nil) {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: ""); i.target = self; i.state = on ? .on : .off; i.representedObject = value; (m ?? menu).addItem(i)
        }
        func submenu(_ title: String, _ fill: (NSMenu) -> Void) { let i = NSMenuItem(title: title, action: nil, keyEquivalent: ""); i.submenu = NSMenu(); fill(i.submenu!); menu.addItem(i) }
        add((note ?? (!enabled ? Words.paused : link.ready ? sharedEdge ? Words.sharedEdge : Words.connected(past: engine.contacts.first?.edge) : Words.waitingShort)).now, nil)
        menu.addItem(.separator())
        add(Words.enable.now, #selector(toggle), on: enabled)
        add(Words.arrange.now, #selector(openArrangement))
        add(Words.setUp.now, #selector(openSetup))
        submenu(Words.speed.now) { m in for (t, v) in [(Words.slow, 1.6), (Words.medium, 2.25), (Words.fast, 3.0)] { add(t.now, #selector(setSpeed), on: engine.config.speed == v, value: v, to: m) } }
        submenu(Words.language.now) { m in for l in Language.allCases { add(l.name, #selector(setLanguage), on: Language.current == l, value: l.rawValue, to: m) } }
        menu.addItem(.separator())
        switch updater.state {
        case .none: add(Words.checkNow.now, #selector(checkForUpdate))
        case let .found(r): add(updateTitle(r).now, #selector(update))
        case let .loading(r): add(Words.downloading(r.version).now, nil)
        }
        add(Words.checkDaily.now, #selector(toggleUpdates), on: defaults.bool(forKey: "checkForUpdates"))
        add(Words.openAtLogin.now, #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        add(Words.stuck.now, nil)
        add(Words.quit.now, #selector(quit))
    }
    @objc private func toggle() { enabled.toggle(); refresh() }
    @objc private func openArrangement() { showArrangement() }
    @objc private func openSetup() { showSetup() }
    @objc private func toggleLogin() {
        do { if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() } } catch { log("login item: \(error)") }
        if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
    @objc private func setSpeed(_ i: NSMenuItem) { defaults.set(i.representedObject, forKey: "speed"); loadConfig() }
    @objc private func setLanguage(_ i: NSMenuItem) { use(.from(i.representedObject as? String)) }
    /// The windows' fixed texts are set when they are made, so others take their place.
    private func use(_ l: Language) {
        guard l != Language.current else { return }
        Language.current = l; defaults.set(l.rawValue, forKey: "language")
        let old = window, shown = old?.visible == true; window = nil; old?.close()
        if shown, let old { showArrangement(); window!.topLeft = old.topLeft }
        let g = guide, open = g?.visible == true; guide = nil; g?.close()
        if open, let g { showSetup(); guide!.topLeft = g.topLeft }
    }

    // MARK: - Updates

    private func lookForUpdate() { if defaults.bool(forKey: "checkForUpdates") { updater.daily(now) } }
    @objc private func toggleUpdates() { defaults.set(!defaults.bool(forKey: "checkForUpdates"), forKey: "checkForUpdates"); lookForUpdate() }
    @objc private func checkForUpdate() {
        updater.check { [self] answered in
            if !answered { tell(Words.checkFailed, Words.checkFailedHelp, Words.openPage) { NSWorkspace.shared.open(Updater.latest) } }
            else if case let .found(r) = updater.state { tell(Words.available(r.version), nil, updateTitle(r)) { self.update() } }
            else if updater.state == .none { tell(Words.newest(updater.version)) }
        }
    }
    private func updateTitle(_ r: Release) -> Text { updater.canInstall ? Words.update(to: r.version) : Words.download(r.version) }
    @objc private func update() {
        guard case let .found(r) = updater.state else { return }
        guard updater.canInstall else { NSWorkspace.shared.open(Updater.latest); return }
        updater.install { [self] failure in
            if failure == nil { Updater.restart() } else { tell(Words.updateFailed(r.version), Words.updateFailedHelp, Words.openPage) { NSWorkspace.shared.open(Updater.latest) } }
        }
    }
    /// A message with one thing to do about it.
    private func tell(_ what: Text, _ help: Text? = nil, _ button: Text? = nil, _ action: () -> Void = {}) {
        let a = NSAlert(); a.messageText = what.now; a.informativeText = help?.now ?? ""
        if let button { a.addButton(withTitle: button.now) }
        a.addButton(withTitle: (button == nil ? Words.ok : Words.notNow).now)
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn { action() }
    }
    @objc private func quit() { NSApp.terminate(nil) }
}

@main struct Main { static func main() { let a = NSApplication.shared, d = App(); a.setActivationPolicy(.accessory); a.delegate = d; withExtendedLifetime(d) { a.run() } } }
