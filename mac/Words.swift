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

    static let chooseFirst = Text(en: "Pair the tablet with this Mac in the tablet's Bluetooth settings, then choose it above.", zh: "先在平板的蓝牙设置里和这台 Mac 配对，再在上面选中它。")
    static let waiting = Text(en: "Waiting for the tablet. Keep its Bluetooth on, and pair it with this Mac if you have not.", zh: "等待平板连接：在平板的蓝牙设置里和这台 Mac 配对，并保持蓝牙打开")
    static let waitingShort = Text(en: "Waiting for the tablet…", zh: "等待平板连接…")
    static let noPermission = Text(en: "Waiting for the Accessibility permission", zh: "等待「辅助功能」权限")
    static let passwordField = Text(en: "A password field is using the keyboard, so you cannot cross now", zh: "有程序正独占键盘（密码框），暂不能滑过去")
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
        [paused, connected, tablet, resolution, rotate, hint, windowTitle, enable, arrange, speed, slow, medium, fast, language, quit,
         chooseFirst, waiting, waitingShort, noPermission, passwordField, choose, display, openAtLogin, stuck, widthLabel, heightLabel, connected(past: nil)]
            + Edge.allCases.map { connected(past: $0) } + Edge.allCases.map { arrangement([($0, "Display"), ($0, "Display")]) }
    }
}
