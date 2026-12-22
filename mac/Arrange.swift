// The arrangement window: the real displays to scale, and the tablet as a tile that is dragged into place.
import Cocoa

struct Screen { var frame: CGRect, name: String, main: Bool }

/// Draws desktop points directly (flipped, so y runs down like CGDisplayBounds).
final class ArrangeView: NSView {
    var screens: [Screen] = [] { didSet { needsDisplay = true } }
    var tile = CGRect.zero { didSet { needsDisplay = true } }
    var tileName = "" { didSet { needsDisplay = true } }
    var moved: ((CGRect) -> Void)?                // called when the tile is let go
    private var grab: CGPoint?
    private var displays: [CGRect] { screens.map(\.frame) }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

    /// Room for the tile on every side, so the picture does not jump while dragging.
    private var toView: CGAffineTransform {
        let all = displays.reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -tile.width, dy: -tile.height)
        guard all.width > 0, all.height > 0 else { return .identity }
        let s = min(bounds.width / all.width, bounds.height / all.height)
        return CGAffineTransform(translationX: bounds.midX, y: bounds.midY).scaledBy(x: s, y: s).translatedBy(x: -all.midX, y: -all.midY)
    }

    override func draw(_: NSRect) {
        let t = toView
        for s in screens { box(s.frame.applying(t), fill: .controlAccentColor.withAlphaComponent(0.22), text: s.name, bar: s.main) }
        box(tile.applying(t), fill: grab == nil ? .systemGray.withAlphaComponent(0.55) : .systemGray, text: tileName, bar: false)
        for c in Layout.contacts(tile, displays) {
            let p = c.edge.position(in: c.display), (a, b) = c.edge.vertical ? (CGPoint(x: p, y: c.lo), CGPoint(x: p, y: c.hi)) : (CGPoint(x: c.lo, y: p), CGPoint(x: c.hi, y: p))
            let line = NSBezierPath(); line.move(to: a.applying(t)); line.line(to: b.applying(t)); line.lineWidth = 4
            NSColor.systemOrange.setStroke(); line.stroke()
        }
    }

    private func box(_ r: CGRect, fill: NSColor, text: String, bar: Bool) {
        let shape = NSBezierPath(roundedRect: r.insetBy(dx: 1.5, dy: 1.5), xRadius: 5, yRadius: 5)
        fill.setFill(); shape.fill(); NSColor.labelColor.withAlphaComponent(0.45).setStroke(); shape.lineWidth = 1; shape.stroke()
        if bar { NSColor.labelColor.withAlphaComponent(0.6).setFill(); NSBezierPath(rect: CGRect(x: r.minX + 5, y: r.minY + 4, width: r.width - 10, height: 4)).fill() }   // the main display's menu bar
        let style = NSMutableParagraphStyle(); style.alignment = .center; style.lineBreakMode = .byTruncatingTail
        (text as NSString).draw(in: CGRect(x: r.minX + 6, y: r.midY - 8, width: r.width - 12, height: 16), withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.labelColor, .paragraphStyle: style])
    }

    private func desktop(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil).applying(toView.inverted()) }
    override func mouseDown(with e: NSEvent) { let p = desktop(e); if tile.contains(p) { grab = CGPoint(x: p.x - tile.minX, y: p.y - tile.minY); needsDisplay = true } }
    override func mouseDragged(with e: NSEvent) {
        guard let grab else { return }
        let p = desktop(e); tile = Layout.snap(CGRect(x: (p.x - grab.x).rounded(), y: (p.y - grab.y).rounded(), width: tile.width, height: tile.height), displays)
    }
    override func mouseUp(with _: NSEvent) { if grab != nil { grab = nil; needsDisplay = true; moved?(tile) } }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .layoutArea }
    override func accessibilityLabel() -> String? {
        Words.arrangement(Layout.contacts(tile, displays).map { c in (c.edge, screens.first { $0.frame == c.display }?.name ?? "") }).now
    }
}

final class ArrangeWindow: NSObject, NSTextFieldDelegate {
    let view = ArrangeView()
    private let window: NSWindow, devices = NSPopUpButton(), width = NSTextField(), height = NSTextField(), status = NSTextField(labelWithString: "")
    private static var choose: String { Words.choose.now }   // shown until the user picks one: a paired phone must never get the keyboard by itself
    var pickDevice: ((String) -> Void)?, resized: ((Double, Double) -> Void)?

    override init() {
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 640, height: 470), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = Words.windowTitle.now; window.isReleasedWhenClosed = false
        let hint = NSTextField(wrappingLabelWithString: Words.hint.now)
        for f in [width, height] { f.delegate = self; f.alignment = .right; f.formatter = { let n = NumberFormatter(); n.minimum = 320; n.maximum = 10000; n.allowsFloats = false; n.usesGroupingSeparator = false; return n }(); f.widthAnchor.constraint(equalToConstant: 58).isActive = true }
        width.setAccessibilityLabel(Words.widthLabel.now); height.setAccessibilityLabel(Words.heightLabel.now); devices.setAccessibilityLabel(Words.tablet.now)
        devices.target = self; devices.action = #selector(picked); devices.widthAnchor.constraint(lessThanOrEqualToConstant: 230).isActive = true
        let turn = NSButton(title: Words.rotate.now, target: self, action: #selector(swap))
        let row = NSStackView(views: [NSTextField(labelWithString: Words.tablet.now), devices, NSTextField(labelWithString: Words.resolution.now), width, NSTextField(labelWithString: "×"), height, turn]); row.spacing = 8
        status.textColor = .secondaryLabelColor; status.lineBreakMode = .byTruncatingTail
        let all = NSStackView(views: [hint, view, row, status]); all.orientation = .vertical; all.alignment = .leading; all.spacing = 12
        all.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20); view.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = all
        all.widthAnchor.constraint(equalToConstant: 640).isActive = true
        view.widthAnchor.constraint(equalToConstant: 600).isActive = true; view.heightAnchor.constraint(equalToConstant: 320).isActive = true
        window.setContentSize(all.fittingSize); window.center()
    }

    var visible: Bool { window.isVisible }
    var topLeft: CGPoint { get { CGPoint(x: window.frame.minX, y: window.frame.maxY) } set { window.setFrameTopLeftPoint(newValue) } }
    func close() { window.close() }
    func show() { NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil); window.makeFirstResponder(nil) }
    /// `names` are the paired devices macOS reports; `device` is the chosen one, or empty.
    func update(names paired: [String], device: String, width w: Double, height h: Double, status text: String) {
        let shown = device.isEmpty ? Self.choose : device, names = paired.contains(shown) ? paired : [shown] + paired
        if devices.itemTitles != names { devices.removeAllItems(); names.forEach { devices.menu!.addItem(NSMenuItem(title: $0, action: nil, keyEquivalent: "")) } }
        if devices.titleOfSelectedItem != shown { devices.selectItem(withTitle: shown) }
        if width.currentEditor() == nil { width.doubleValue = w }; if height.currentEditor() == nil { height.doubleValue = h }
        let label = device.isEmpty ? Words.tablet.now : device; if view.tileName != label { view.tileName = label }; if status.stringValue != text { status.stringValue = text }
    }
    @objc private func picked() { if let t = devices.titleOfSelectedItem, t != Self.choose { pickDevice?(t) } }
    @objc private func swap() { resized?(height.doubleValue, width.doubleValue) }
    func controlTextDidEndEditing(_: Notification) { if width.doubleValue >= 320, height.doubleValue >= 320 { resized?(width.doubleValue, height.doubleValue) } }
}
