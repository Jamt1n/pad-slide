// The set-up window: three steps that tick themselves off, each with a button that opens the right place.
import Cocoa

final class SetupWindow: NSObject {
    private final class Row {
        let mark = NSImageView(), title = NSTextField(labelWithString: ""), text = NSTextField(wrappingLabelWithString: ""), button = NSButton(title: "", target: nil, action: nil)
    }
    private let window: NSWindow, rows = [Row(), Row(), Row()], devices = NSPopUpButton(), languages = NSPopUpButton(), next = NSButton(title: Words.arrange.now, target: nil, action: nil)
    private var steps: [Setup.Step] = []
    var act: ((Setup.Action) -> Void)?, pickDevice: ((String) -> Void)?, pickLanguage: ((Language) -> Void)?, arrange: (() -> Void)?

    override init() {
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 560, height: 420), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = Words.setupTitle.now; window.isReleasedWhenClosed = false
        let head = NSTextField(labelWithString: Words.setupHead.now); head.font = .systemFont(ofSize: 20, weight: .semibold)
        for l in Language.allCases { languages.addItem(withTitle: l.name) }
        languages.selectItem(withTitle: Language.current.name); languages.target = self; languages.action = #selector(language); languages.setAccessibilityLabel(Words.language.now)
        let top = NSStackView(views: [head, NSView(), languages])
        let all = NSStackView(views: [top]); all.orientation = .vertical; all.alignment = .leading; all.spacing = 18
        for (i, r) in rows.enumerated() {
            r.title.font = .systemFont(ofSize: 13, weight: .semibold); r.text.textColor = .secondaryLabelColor; r.text.preferredMaxLayoutWidth = 330
            r.button.target = self; r.button.action = #selector(pressed); r.button.tag = i
            r.mark.symbolConfiguration = .init(pointSize: 22, weight: .regular); r.mark.widthAnchor.constraint(equalToConstant: 30).isActive = true
            let words = NSStackView(views: i == 2 ? [r.title, r.text, devices] : [r.title, r.text]); words.orientation = .vertical; words.alignment = .leading; words.spacing = 4
            words.widthAnchor.constraint(equalToConstant: 334).isActive = true
            if i == 2 { words.setCustomSpacing(8, after: r.text) }
            r.button.setContentHuggingPriority(.required, for: .horizontal)
            let row = NSStackView(views: [r.mark, words, NSView(), r.button]); row.alignment = .top; row.spacing = 10
            all.addArrangedSubview(row); row.widthAnchor.constraint(equalToConstant: 520).isActive = true
        }
        devices.target = self; devices.action = #selector(device); devices.setAccessibilityLabel(Words.tablet.now); devices.widthAnchor.constraint(lessThanOrEqualToConstant: 300).isActive = true
        let last = NSTextField(labelWithString: Words.setupLast.now); last.textColor = .secondaryLabelColor
        next.target = self; next.action = #selector(done); next.keyEquivalent = "\r"
        let bottom = NSStackView(views: [last, NSView(), next])
        let line = NSBox(); line.boxType = .separator
        for v in [line, bottom] as [NSView] { all.addArrangedSubview(v) }
        for v in [top, line, bottom] as [NSView] { v.widthAnchor.constraint(equalToConstant: 520).isActive = true }
        all.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
        window.contentView = all
        window.center()
    }

    var visible: Bool { window.isVisible }
    var topLeft: CGPoint { get { CGPoint(x: window.frame.minX, y: window.frame.maxY) } set { window.setFrameTopLeftPoint(newValue) } }
    func close() { window.close() }
    func show() { NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil) }

    /// `paired` are the devices macOS knows; `chosen` is the user's tablet, or empty.
    func update(_ setup: Setup, paired: [String], chosen: String) {
        let new = setup.steps, choose = Words.choose.now, shown = chosen.isEmpty ? choose : chosen, names = paired.contains(shown) ? paired : [shown] + paired
        if devices.itemTitles != names { devices.removeAllItems(); names.forEach { devices.menu!.addItem(NSMenuItem(title: $0, action: nil, keyEquivalent: "")) } }
        if devices.titleOfSelectedItem != shown { devices.selectItem(withTitle: shown) }
        devices.isHidden = setup.bluetooth != .on || (paired.isEmpty && chosen.isEmpty)
        next.isEnabled = setup.tablet != .none
        guard new != steps else { return }
        let ticked = !steps.isEmpty && zip(steps, new).contains { !$0.done && $1.done }, current = new.firstIndex { !$0.done }
        steps = new
        for (i, (r, s)) in zip(rows, new).enumerated() {
            r.title.stringValue = s.title.now; r.text.stringValue = s.text.now
            r.mark.image = NSImage(systemSymbolName: s.done ? "checkmark.circle.fill" : i == current ? "\(i + 1).circle.fill" : "\(i + 1).circle", accessibilityDescription: s.done ? Words.stepDone.now : "\(i + 1)")
            r.mark.contentTintColor = s.done ? .systemGreen : i == current ? .controlAccentColor : .secondaryLabelColor
            r.button.isHidden = s.action == nil; r.button.title = (s.action == .askBluetooth || s.action == .accessibility ? Words.allow : Words.openSettings).now
        }
        let corner = topLeft; window.setContentSize(window.contentView!.fittingSize); topLeft = corner
        if ticked, visible { show() }              // back from System Settings, on to the next step
    }

    @objc private func pressed(_ b: NSButton) { if let a = steps[b.tag].action { act?(a) } }
    @objc private func device() { if let t = devices.titleOfSelectedItem, t != Words.choose.now { pickDevice?(t) } }
    @objc private func language() { pickLanguage?(Language.allCases[languages.indexOfSelectedItem]) }
    @objc private func done() { close(); arrange?() }
}
