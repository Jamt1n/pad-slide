//! Every text the user sees, in both languages. The log and the copied diagnostics take the English one.
use std::borrow::Cow;

#[derive(Clone, Copy, PartialEq, Eq, Debug, Default)]
pub enum Language { #[default] En, Zh }

impl Language {
    pub const ALL: [Language; 2] = [Language::En, Language::Zh];
    pub fn parse(code: &str) -> Language { Language::ALL.into_iter().find(|l| l.code() == code).unwrap_or_default() }
    pub fn code(self) -> &'static str { match self { Language::En => "en", Language::Zh => "zh" } }
    /// As shown in the language menu, never translated.
    pub fn name(self) -> &'static str { match self { Language::En => "English", Language::Zh => "中文" } }
}

#[derive(Clone, PartialEq, Eq, Debug)]
pub struct Text { pub en: Cow<'static, str>, pub zh: Cow<'static, str> }

impl Text {
    pub fn get(&self, l: Language) -> &str { match l { Language::En => &self.en, Language::Zh => &self.zh } }
}

const fn t(en: &'static str, zh: &'static str) -> Text { Text { en: Cow::Borrowed(en), zh: Cow::Borrowed(zh) } }
fn made(en: String, zh: String) -> Text { Text { en: en.into(), zh: zh.into() } }

pub const NOTHING: Text = t("", "");
pub const PAUSED: Text = t("Paused", "已暂停");
pub const CONNECTED: Text = t("Tablet connected", "平板已连接");
pub const TABLET: Text = t("Tablet", "平板");
pub const RESOLUTION: Text = t("Resolution", "分辨率");
pub const ROTATE: Text = t("Rotate", "横竖对调");
pub const HINT: Text = t("Drag the grey tablet to where the real one stands. The pointer can cross where the line is orange.", "把灰色的平板拖到它实际摆放的位置。橙色的线是鼠标能滑过去的地方。");
pub const PAIR_FIRST: Text = t("First pair the tablet: on the tablet, open Settings > Bluetooth, tap the name of this PC, and confirm if you are asked. After that, drag the grey tablet to where the real one stands.", "先配对平板：在平板上打开「设置 > 蓝牙」，点这台电脑的名字，出现询问就确认。连上以后，把灰色的平板拖到它实际摆放的位置。");
pub const TITLE: Text = t("PadSlide: Arrange", "PadSlide 排列");
pub const ENABLE: Text = t("Allow crossing to the tablet", "启用滑屏");
pub const ARRANGE: Text = t("Arrange…", "排列…");
pub const SLOW: Text = t("Slow", "慢");
pub const MEDIUM: Text = t("Medium", "中");
pub const FAST: Text = t("Fast", "快");
pub const LANGUAGE: Text = t("Language (语言)", "语言 (Language)");
pub const QUIT: Text = t("Quit PadSlide", "退出");
pub const COPY: Text = t("Copy diagnostics", "复制诊断信息");
pub const COPIED: Text = t("Diagnostics copied. Paste them into your report.", "诊断信息已复制，可以直接粘贴发出来");
pub const UNNAMED: Text = t("Unnamed device", "未命名设备");
pub const NO_DEVICES: Text = t("Not connected yet", "还没有连接");
pub const START_WITH_WINDOWS: Text = t("Start with Windows", "开机启动");
pub const STUCK: Text = t("Stuck? Press left Ctrl three times to return to the PC", "卡住时：连按三下左 Ctrl 回到电脑");
pub const CHECK_NOW: Text = t("Check for updates…", "检查更新…");
pub const CHECK_DAILY: Text = t("Check for updates every day", "每天自动检查更新");
pub const CHECK_FAILED: Text = t("PadSlide could not find out whether there is a new version. Check your internet connection and try again.", "没能查到有没有新版本。请检查网络后再试。");
pub const NO_BLUETOOTH: Text = t("This PC has no Bluetooth, or its Bluetooth driver is missing.", "这台电脑没有蓝牙，或蓝牙驱动没装好");
pub const BLUETOOTH_OFF: Text = t("Bluetooth is off on this PC. Turn it on.", "电脑的蓝牙没有打开，请先打开");
pub const NO_PERIPHERAL: Text = t("This Bluetooth adapter cannot act as a keyboard and mouse (no low energy peripheral role). Try a USB adapter with Bluetooth 5.0 or later.", "这台电脑的蓝牙适配器不能当键盘鼠标用（不支持低功耗外设模式）。换一个蓝牙 5.0 以上的 USB 适配器再试");
pub const STARTING: Text = t("Starting the Bluetooth keyboard and mouse…", "正在启动蓝牙键鼠…");

/// `n` counts from 1; the first is the main display.
pub fn display(n: usize, w: f64, h: f64) -> Text {
    if n == 1 { made(format!("Main display {w}×{h}"), format!("主显示器 {w}×{h}")) } else { made(format!("Display {n} {w}×{h}"), format!("显示器 {n} {w}×{h}")) }
}
pub fn pointer_speed(name: &Text) -> Text { made(format!("Pointer speed: {}", name.en), format!("指针速度：{}", name.zh)) }
pub fn newest(version: &str) -> Text { made(format!("PadSlide {version} is the newest version."), format!("PadSlide {version} 已经是最新版本。")) }
pub fn available(version: &str) -> Text { made(format!("PadSlide {version} is available. Open the download page?"), format!("PadSlide 有新版本 {version}。打开下载页吗？")) }
pub fn click_to_download(version: &str) -> Text { made(format!("PadSlide {version} is available. Click here to open the download page."), format!("PadSlide 有新版本 {version}，点这里打开下载页。")) }
pub fn download(version: &str) -> Text { made(format!("Download {version}…"), format!("下载 {version}…")) }
pub fn cannot_publish(error: &str) -> Text { made(format!("Cannot publish the keyboard and mouse service: {error}"), format!("无法发布键鼠服务：{error}")) }
pub fn cannot_create_part(id: u16, error: &str) -> Text {
    made(format!("Cannot create part {id:#x} of the keyboard and mouse service: {error}"), format!("无法创建键鼠服务的 {id:#x}：{error}"))
}
pub fn cannot_create_descriptor(error: &str) -> Text { made(format!("Cannot create the report descriptor: {error}"), format!("无法创建报告描述：{error}")) }
pub fn bluetooth_error(message: &str, code: i32) -> Text { made(format!("Bluetooth error: {message} {code:#010x}"), format!("蓝牙出错：{message} {code:#010x}")) }
pub fn waiting_to_pair(pc: &str) -> Text {
    made(format!("Waiting for a tablet. In the tablet's Bluetooth settings, tap \"{pc}\" to pair."), format!("等待平板：在平板的蓝牙设置里点「{pc}」配对"))
}
pub fn waiting_to_reconnect(pc: &str) -> Text {
    made(format!("Waiting for the tablet to reconnect. If it does not, tap \"{pc}\" in the tablet's Bluetooth settings. If that fails, unpair and pair again."),
        format!("等待平板重新连接。连不上时，在平板的蓝牙设置里点「{pc}」；还不行就取消配对再配一次"))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn all() -> Vec<Text> {
        let mut v = vec![PAUSED, CONNECTED, TABLET, RESOLUTION, ROTATE, HINT, PAIR_FIRST, TITLE, ENABLE, ARRANGE, SLOW, MEDIUM, FAST, LANGUAGE, QUIT, COPY, COPIED,
            UNNAMED, NO_DEVICES, START_WITH_WINDOWS, STUCK, NO_BLUETOOTH, BLUETOOTH_OFF, NO_PERIPHERAL, STARTING, CHECK_NOW, CHECK_DAILY, CHECK_FAILED];
        v.extend([display(1, 1920.0, 1080.0), display(2, 1920.0, 1080.0), pointer_speed(&SLOW), cannot_publish("x"), cannot_create_part(0x2a4d, "x"),
            cannot_create_descriptor("x"), bluetooth_error("x", 1), waiting_to_pair("PC"), waiting_to_reconnect("PC"),
            newest("0.5"), available("0.5"), click_to_download("0.5"), download("0.5")]);
        v
    }

    #[test]
    fn english_has_no_chinese_and_chinese_is_there() {
        let cjk = |s: &str| s.chars().any(|c| matches!(c, '\u{2e80}'..='\u{9fff}' | '\u{f900}'..='\u{faff}' | '\u{ff00}'..='\u{ffef}'));
        for text in all() {
            assert!(!text.zh.is_empty(), "{text:?}");
            assert_eq!(cjk(&text.en), text == LANGUAGE, "{text:?}");
        }
        assert_eq!(Language::ALL.map(|l| cjk(l.name())), [false, true]);
    }

    #[test]
    fn unknown_language_is_english() {
        for l in Language::ALL { assert_eq!(Language::parse(l.code()), l) }
        for code in ["", "fr", "ZH"] { assert_eq!(Language::parse(code), Language::En) }
    }
}
