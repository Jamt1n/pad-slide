// Every text the interface shows, in both languages. Log lines are English and stay where they are written.
import Foundation

enum Language: String, CaseIterable {
    case en, zh
    var name: String { self == .en ? "English" : "中文" }
    static var current = Language.en
    static func from(_ setting: String?) -> Language { setting.flatMap(Language.init(rawValue:)) ?? .en }
}

struct Text: Equatable {
    let en, zh: String
    var now: String { Language.current == .en ? en : zh }
}

enum Words {
    static let paused = Text(en: "Paused", zh: "已暂停")
    static let connected = Text(en: "Tablet connected", zh: "平板已连接")
    static let tablet = Text(en: "Tablet", zh: "平板")
    static let resolution = Text(en: "Resolution", zh: "分辨率")
    static let rotate = Text(en: "Rotate", zh: "横竖对调")
    static let hint = Text(en: "Drag the grey tablet to where the real one stands. The pointer can cross where the line is orange.", zh: "把灰色的平板拖到它实际摆放的位置。橙色的线是鼠标能滑过去的地方。")
    static let windowTitle = Text(en: "PadSlide: Arrange", zh: "PadSlide 排列")
    static let enable = Text(en: "Allow crossing to the tablet", zh: "启用滑屏")
    static let arrange = Text(en: "Arrange…", zh: "排列…")
    static let speed = Text(en: "Pointer speed", zh: "指针速度")
    static let slow = Text(en: "Slow", zh: "慢")
    static let medium = Text(en: "Medium", zh: "中")
    static let fast = Text(en: "Fast", zh: "快")
    static let language = Text(en: "Language (语言)", zh: "语言 (Language)")
    static let quit = Text(en: "Quit PadSlide", zh: "退出")

    // Updates
    static let checkNow = Text(en: "Check for Updates…", zh: "检查更新…")
    static let checkDaily = Text(en: "Check for updates every day", zh: "每天自动检查更新")
    static let checkFailed = Text(en: "The check for updates failed", zh: "没能检查更新"), checkFailedHelp = Text(en: "Check your internet connection and try again.", zh: "请检查网络后再试。")
    static let openPage = Text(en: "Open Download Page", zh: "打开下载页")
    static let ok = Text(en: "OK", zh: "好")
    static let notNow = Text(en: "Not Now", zh: "以后再说")
    static func available(_ version: String) -> Text { Text(en: "PadSlide \(version) is available", zh: "PadSlide 有新版本 \(version)") }
    static func newest(_ version: String) -> Text { Text(en: "PadSlide \(version) is the newest version", zh: "PadSlide \(version) 已经是最新版本") }
    static func update(to version: String) -> Text { Text(en: "Update to \(version) and Restart", zh: "更新到 \(version) 并重启") }
    static func download(_ version: String) -> Text { Text(en: "Download \(version)…", zh: "下载 \(version)…") }
    static func downloading(_ version: String) -> Text { Text(en: "Downloading \(version)…", zh: "正在下载 \(version)…") }
    static func updateFailed(_ version: String) -> Text { Text(en: "PadSlide \(version) could not be installed", zh: "没能装上 PadSlide \(version)") }
    static let updateFailedHelp = Text(en: "Your current version still works. You can also download the new one and drag it into Applications yourself.", zh: "现在的版本还能照常用。你也可以自己下载新版，再拖进「应用程序」。")

    // The set-up window
    static let setUp = Text(en: "Set Up…", zh: "设置向导…")
    static let setupTitle = Text(en: "PadSlide: Set Up", zh: "PadSlide 设置向导")
    static let setupHead = Text(en: "Three steps to use your tablet", zh: "三步就能用上平板")
    static let setupLast = Text(en: "Then show PadSlide where the tablet stands.", zh: "最后告诉 PadSlide 平板摆在哪边。")
    static let stepDone = Text(en: "Done", zh: "已完成")
    static let allow = Text(en: "Allow…", zh: "允许…")
    static let openSettings = Text(en: "Open Settings…", zh: "打开设置…")
    static let bluetoothTitle = Text(en: "Allow Bluetooth", zh: "允许使用蓝牙")
    static let bluetoothStarting = Text(en: "Checking Bluetooth…", zh: "正在检查蓝牙…")
    static let bluetoothAsk = Text(en: "To the tablet, PadSlide is a Bluetooth mouse and keyboard. macOS asks you once to allow this.", zh: "在平板看来，PadSlide 就是一套蓝牙鼠标和键盘。macOS 会问你一次是否允许。")
    static let bluetoothRefused = Text(en: "macOS does not let PadSlide use Bluetooth. Click the button, then turn on PadSlide in the list.", zh: "macOS 没有允许 PadSlide 使用蓝牙。点按钮，在列表里打开 PadSlide。")
    static let bluetoothMissing = Text(en: "macOS reports no usable Bluetooth on this Mac.", zh: "macOS 显示这台 Mac 没有可用的蓝牙。")
    static let bluetoothOff = Text(en: "Bluetooth is off on this Mac. Turn it on.", zh: "这台 Mac 的蓝牙没有打开，请先打开。")
    static let bluetoothOn = Text(en: "Bluetooth is on.", zh: "蓝牙已打开。")
    static let accessibilityTitle = Text(en: "Allow Accessibility", zh: "允许「辅助功能」")
    static let accessibilityOff = Text(en: "PadSlide needs this to hand your mouse and keyboard to the tablet. Click the button. In the question from macOS choose Open System Settings, then turn on PadSlide in the list. Is it on already? Remove it with the − button, then click here again.", zh: "有了它，PadSlide 才能把鼠标和键盘交给平板。点按钮，在 macOS 的询问里选「打开系统设置」，再在列表里打开 PadSlide。如果本来就开着：选中它，点「−」移除，再回来点一次按钮。")
    static let accessibilityOn = Text(en: "Allowed.", zh: "已允许。")
    static let pairTitle = Text(en: "Pair the tablet", zh: "配对平板")
    static let pairLater = Text(en: "This comes after Bluetooth is on.", zh: "蓝牙打开后再做这一步。")
    static func pair(with mac: String) -> Text {
        Text(en: "On the tablet, open Settings > Bluetooth and tap “\(mac)”. Confirm the code on both, then choose the tablet below. Is this Mac not in the tablet's list? Click the button and leave Bluetooth settings open.",
             zh: "在平板上打开「设置 > 蓝牙」，点「\(mac)」，两边都确认配对码，然后在下面选中平板。平板上找不到这台 Mac 时，点按钮，让蓝牙设置页一直开着。")
    }
    static func connecting(to mac: String) -> Text {
        Text(en: "Connecting. Keep the tablet's Bluetooth on. If nothing happens within a minute, remove “\(mac)” in the tablet's Bluetooth settings and pair again.",
             zh: "正在连接，请保持平板的蓝牙打开。一分钟还没连上，就在平板的蓝牙设置里删掉「\(mac)」，重新配对。")
    }

    static let chooseFirst = Text(en: "Pair the tablet with this Mac in the tablet's Bluetooth settings, then choose it above.", zh: "先在平板的蓝牙设置里和这台 Mac 配对，再在上面选中它。")
    static let waiting = Text(en: "Waiting for the tablet. Keep its Bluetooth on, and pair it with this Mac if you have not.", zh: "等待平板连接：在平板的蓝牙设置里和这台 Mac 配对，并保持蓝牙打开")
    static let waitingShort = Text(en: "Waiting for the tablet…", zh: "等待平板连接…")
    static let noPermission = Text(en: "Waiting for the Accessibility permission", zh: "等待「辅助功能」权限")
    static let noBluetooth = Text(en: "Waiting for the Bluetooth permission", zh: "等待「蓝牙」权限")
    static let passwordField = Text(en: "A password field is using the keyboard, so you cannot cross now", zh: "有程序正独占键盘（密码框），暂不能滑过去")
    static let sharedEdge = Text(en: "Universal Control uses this edge too. Move the tablet to a free stretch.", zh: "「通用控制」也在用这段边，请把平板挪到空着的一段")
    static let choose = Text(en: "Choose a tablet…", zh: "选择平板…")
    static let display = Text(en: "Display", zh: "显示器")
    static let openAtLogin = Text(en: "Open at Login", zh: "登录时启动")
    static let stuck = Text(en: "Stuck? Press left Ctrl three times to return to the Mac", zh: "卡住时：连按三下左 Ctrl 回到 Mac")
    static let widthLabel = Text(en: "Tablet width in pixels", zh: "平板宽度（像素）")
    static let heightLabel = Text(en: "Tablet height in pixels", zh: "平板高度（像素）")

    /// The menu's first line while connected; `edge` is the display edge that leads to the tablet.
    static func connected(past edge: Edge?) -> Text {
        let (en, zh) = switch edge {
        case .left: ("the left edge", "左"); case .right: ("the right edge", "右"); case .top: ("the top edge", "上"); case .bottom: ("the bottom edge", "下")
        case nil: ("the edge of the screen", "")
        }
        return Text(en: "Tablet connected. Push the pointer past \(en).", zh: "平板已连接，鼠标推过屏幕\(zh)边缘即可")
    }
    /// What VoiceOver says for the arrangement picture.
    static func arrangement(_ places: [(edge: Edge, display: String)]) -> Text {
        let en = places.map { p in
            let side = switch p.edge { case .left: "on the left of"; case .right: "on the right of"; case .top: "above"; case .bottom: "below" }
            return "\(side) \(p.display)"
        }
        let zh = places.map { p in
            let side = switch p.edge { case .left: "左边"; case .right: "右边"; case .top: "上方"; case .bottom: "下方" }
            return p.display + side
        }
        return Text(en: "Tablet " + en.joined(separator: " and "), zh: "平板在" + zh.joined(separator: "、"))
    }

    /// For the tests. A new text goes in here too.
    static var all: [Text] {
        [checkNow, checkDaily, checkFailed, checkFailedHelp, updateFailedHelp, openPage, ok, notNow, available("0.5"), newest("0.5"), update(to: "0.5"), download("0.5"), downloading("0.5"), updateFailed("0.5"),
         paused, connected, tablet, resolution, rotate, hint, windowTitle, enable, arrange, speed, slow, medium, fast, language, quit,
         chooseFirst, waiting, waitingShort, noPermission, noBluetooth, passwordField, sharedEdge, choose, display, openAtLogin, stuck, widthLabel, heightLabel, connected(past: nil),
         setUp, setupTitle, setupHead, setupLast, stepDone, allow, openSettings, bluetoothTitle, bluetoothStarting, bluetoothAsk, bluetoothRefused, bluetoothMissing, bluetoothOff, bluetoothOn,
         accessibilityTitle, accessibilityOff, accessibilityOn, pairTitle, pairLater, pair(with: "Mac"), connecting(to: "Mac")]
            + Edge.allCases.map { connected(past: $0) } + Edge.allCases.map { arrangement([($0, "Display"), ($0, "Display")]) }
    }
}
