// System side: event tap, cursor, menu bar. The decisions are in Core.swift, the Bluetooth link in BTLink.m.
import Carbon.HIToolbox
import Cocoa
import CoreBluetooth

func log(_ s: String) {                           // connection and crossing events only, never what is typed
    let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm:ss.SSS"
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/PadSlide.log")
    let data = Data("\(f.string(from: Date())) \(s)\n".utf8)
    if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(data); try? h.close() } else { try? data.write(to: url) }
}

/// Hides and freezes the Mac's cursor while the tablet is being controlled.
final class Cursor {
    private var parked = false
    private lazy var canHide: Bool = {            // private WindowServer property; without it the cursor just stays visible
        guard let conn = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_CGSDefaultConnection"), let set = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSSetConnectionProperty") else { return false }
        typealias Conn = @convention(c) () -> Int32
        typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        let id = unsafeBitCast(conn, to: Conn.self)()
        return unsafeBitCast(set, to: SetProperty.self)(id, id, "SetsCursorInBackground" as CFString, kCFBooleanTrue) == 0
    }()
    func park() { guard !parked else { return }; parked = true; CGAssociateMouseAndMouseCursorPosition(0); if canHide { CGDisplayHideCursor(CGMainDisplayID()) } }
    func restore(to p: CGPoint) {
        guard parked else { return }; parked = false
        CGWarpMouseCursorPosition(p); CGAssociateMouseAndMouseCursorPosition(1); if canHide { CGDisplayShowCursor(CGMainDisplayID()) }
    }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate, CBCentralManagerDelegate {
    private let defaults = UserDefaults.standard
    private var engine = Engine(), cursor = Cursor()
    private var link: BTLink!, bluetooth: CBCentralManager!, linkStarted = false
    private var tap: CFMachPort?, sender: DispatchSourceTimer?, activity: NSObjectProtocol?
    private var item: NSStatusItem!, signals: [DispatchSourceSignal] = []
    private var enabled = true, note: String?, permissions = "", sawKey = false
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    func applicationDidFinishLaunching(_: Notification) {
        log("--- started")
        defaults.register(defaults: ["device": "平板", "side": "right", "speed": 2.25, "pointsPerNotch": 40.0, "pushToEnter": 40.0, "pushToExit": 60.0])
        loadConfig(); readDisplays()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.menu = NSMenu(); item.menu!.delegate = self
        link = BTLink(deviceName: defaults.string(forKey: "device")!)
        link.log = { log($0) }
        link.onReadyChange = { [weak self] _ in self?.refresh() }
        bluetooth = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.readDisplays(); self?.leave("显示器变化") }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.leave("屏幕休眠") }
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.leave("锁屏") }
        for s in [SIGTERM, SIGINT] { signal(s, SIG_IGN); let src = DispatchSource.makeSignalSource(signal: s, queue: .main); src.setEventHandler { NSApp.terminate(nil) }; src.resume(); signals.append(src) }
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.watch() }
        refresh()
    }

    func applicationWillTerminate(_: Notification) { leave("退出"); pump(); link.stop(); log("stopped") }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        log("bluetooth state \(c.state.rawValue), permission \(CBManager.authorization.rawValue)")
        if c.state == .poweredOn, !linkStarted { linkStarted = true; link.start() }
        refresh()
    }

    // MARK: - State

    private func loadConfig() {
        engine.config.side = Side(rawValue: defaults.string(forKey: "side")!) ?? .right
        engine.config.speed = defaults.double(forKey: "speed"); engine.config.pointsPerNotch = max(1, defaults.double(forKey: "pointsPerNotch"))
        engine.config.pushToEnter = defaults.double(forKey: "pushToEnter"); engine.config.pushToExit = defaults.double(forKey: "pushToExit")
    }

    private func readDisplays() {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &n); engine.displays = ids.prefix(Int(n)).map(CGDisplayBounds)
    }

    /// Twice a second: start the tap once allowed, and never let keys leak into a password field.
    private func watch() {
        let allowed = "accessibility \(AXIsProcessTrusted()), input monitoring \(CGPreflightListenEventAccess())"
        if allowed != permissions { permissions = allowed; log(allowed) }
        if tap == nil, AXIsProcessTrusted() { startTap() }
        let secure = IsSecureEventInputEnabled()
        if secure, engine.remote { leave("Mac 正在输入密码") }
        let text = tap == nil ? "等待「辅助功能」权限" : secure ? "有程序正独占键盘（密码框），暂不能滑过去" : nil
        if text != note { note = text; refresh() }
    }

    private func refresh() {
        engine.available = link.ready && enabled && tap != nil && note == nil
        settle()
        let symbol = engine.remote ? "cursorarrow.rays" : "ipad.landscape"
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "PadSlide")
        item.button?.appearsDisabled = !engine.available
    }

    private func leave(_ why: String) { engine.leave(why, at: now); settle() }

    /// Apply crossings the engine decided on, and run the sender while there is something to send.
    private func settle() {
        var changed = false
        for c in engine.takeChanges() {
            changed = true
            switch c {
            case .entered: log("to tablet"); cursor.park()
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
        if link.ready { engine.pump(at: now) { r in link.sendReport(r.id, bytes: r.bytes, length: UInt(r.bytes.count)) } }
        if engine.idle || (!engine.remote && !link.ready) { sender?.cancel(); sender = nil; if let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil } }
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
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { log("tap was disabled (\(type.rawValue)); re-enabled"); leave("系统暂停了接管"); if let tap { CGEvent.tapEnable(tap: tap, enable: true) }; return false }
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
        add(note ?? (!enabled ? "已暂停" : link.ready ? "平板已连接，鼠标推过屏幕\(engine.config.side == .right ? "右" : "左")边缘即可" : "等待平板连接…"), nil)
        menu.addItem(.separator())
        add("启用滑屏", #selector(toggle), on: enabled)
        submenu("平板的位置") { m in for (t, v) in [("屏幕右侧", "right"), ("屏幕左侧", "left")] { add(t, #selector(setSide), on: engine.config.side.rawValue == v, value: v, to: m) } }
        submenu("指针速度") { m in for (t, v) in [("慢", 1.6), ("中", 2.25), ("快", 3.0)] { add(t, #selector(setSpeed), on: engine.config.speed == v, value: v, to: m) } }
        menu.addItem(.separator())
        add("卡住时：连按三下左 Ctrl 回到 Mac", nil)
        add("退出", #selector(quit))
    }
    @objc private func toggle() { enabled.toggle(); refresh() }
    @objc private func setSide(_ i: NSMenuItem) { defaults.set(i.representedObject, forKey: "side"); loadConfig() }
    @objc private func setSpeed(_ i: NSMenuItem) { defaults.set(i.representedObject, forKey: "speed"); loadConfig() }
    @objc private func quit() { NSApp.terminate(nil) }
}

@main struct Main { static func main() { let a = NSApplication.shared, d = App(); a.setActivationPolicy(.accessory); a.delegate = d; withExtendedLifetime(d) { a.run() } } }
