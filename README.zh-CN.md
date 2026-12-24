<p align="center"><img src="docs/icon.png" width="112" alt="PadSlide 图标"></p>

<h1 align="center">PadSlide</h1>

<p align="center">
  用电脑的鼠标和键盘直接操作安卓平板。<br>
  把鼠标推过屏幕边缘，它就到了平板上。
</p>

<p align="center">
  <a href="../../releases/latest"><b>下载</b></a> ·
  <a href="#安装">安装</a> ·
  <a href="#不好用的时候">不好用的时候</a> ·
  <a href="README.md">English</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/arrange-zh-dark.png">
    <img src="docs/arrange-zh-light.png" width="620" alt="排列窗口：灰色的平板贴着蓝色显示器的右边，橙色的线标出鼠标能滑过去的地方。">
  </picture>
</p>

- **平板不用装软件。** 电脑在平板眼里就是一套蓝牙键鼠。不用数据线、Wi-Fi、root，也不用开 USB 调试。
- **放在哪边都行。** 像摆放第二台显示器一样，把平板拖到它实际的位置。橙色的线就是鼠标能滑过去的地方。
- **指针速度均匀。** 鼠标动得快时，安卓会自动加速。PadSlide 算出这部分加速，发送前先抵消掉。
- **复制粘贴的按键不变。** 在 Mac 上，左 Command 到了平板就当 Ctrl 用，Command+C、Command+V 照样能用。
- **随时能回来。** 连按三下左 Ctrl 就回到电脑。连接断开或 Mac 锁屏时，也会自动回来。

## 目前的状态

PadSlide 刚做出来，测过的设备很少。

| | Mac | Windows |
|---|---|---|
| **测过** | Apple 芯片，macOS 26.6，配一台 Android 16 平板 | **还没在真的电脑上跑过**，只在 Wine 里测过窗口和滑动逻辑 |
| **系统** | macOS 13 以上 | Windows 10（2004 以上）或 Windows 11 |
| **蓝牙** | 经典蓝牙 | 低功耗蓝牙，适配器要支持「外设模式」，不支持时软件会提示 |
| **权限** | 蓝牙、辅助功能 | 无 |

如果你在 Windows、Intel Mac 或别的平板上用了，欢迎[提个 issue](../../issues) 说说结果。

## 安装

在[最新版本](../../releases/latest)里下载对应的文件。两个文件都没有付费的开发者签名，第一次打开时系统会拦一下。

**Mac**

1. 打开 `.dmg`，把 PadSlide 拖进「应用程序」。
2. 打开 PadSlide。被系统拦住时，到「系统设置 → 隐私与安全性」点「仍要打开」。
3. 设置向导会自己打开，带你走三步，做完一步勾掉一步：允许「蓝牙」、允许「辅助功能」、配对平板。
4. 点「排列…」，核对平板的分辨率，再把它拖到实际的位置。

想再打开向导，点 PadSlide 图标 →「设置向导…」。

**Windows**

1. 解压后运行 `PadSlide.exe`。被系统拦住时，点「更多信息 → 仍要运行」。
2. 窗口顶上会告诉你怎么配对：在平板的蓝牙设置里点这台电脑的名字。
3. 在同一个窗口里核对平板的分辨率，再把它拖到实际的位置。

完整说明见 [mac/安装说明.txt](mac/安装说明.txt) 和 [win/使用说明.txt](win/使用说明.txt)。

**界面默认是英文。** 在 Mac 的设置向导右上角就能换成中文。也可以点 PadSlide 图标，在「Language (语言)」里选「中文」。

## 更新

PadSlide 启动时检查一次有没有新版本，之后每天一次。想马上检查，点 PadSlide 图标 →「检查更新…」。不想让它自动检查，在同一个菜单里关掉「每天自动检查更新」。

- **Mac：** 有新版本时，菜单栏图标上会多一个小圆点。点图标 →「更新到 … 并重启」就行。PadSlide 只会装签名和你现在这份相同的版本，更新后权限还在。
- **Windows：** 有新版本时会弹出通知。程序没有签名可以核对，所以只帮你打开下载页，下载后自己替换 `PadSlide.exe`。

**从 0.4 或更早的版本升级，** 要自己下载一次新版。签名换了，所以 Mac 上还要重新允许「蓝牙」和「辅助功能」。列表里已经有 PadSlide 的话，先选中它，点「−」移除。

## 使用

| 想做什么 | 怎么做 |
|---|---|
| 到平板上 | 鼠标移过橙色线 |
| 回到电脑 | 在平板上往回移，移过平板边缘 |
| 鼠标卡住了，要回来 | 连按三下左 Ctrl |
| 给平板换个位置 | 点 PadSlide 图标 →「排列…」 |
| 调指针快慢 | 点 PadSlide 图标 →「指针速度」 |
| 切换中英文 | 点 PadSlide 图标 →「语言 (Language)」 |

图标在 Mac 的菜单栏里；在 Windows 的托盘里，要点右键。

## 不好用的时候

**滑不过去。** 先看排列窗口里的状态。已经连接的话，要从有橙色线的地方过去。Mac 上再看看「系统设置 → 隐私与安全性 → 辅助功能」里有没有打开 PadSlide。正在输入密码时滑不过去。

**鼠标落点不对，或者太早回来。** 排列窗口里的分辨率要和平板现在的横竖方向一致。平板转了方向，就点「横竖对调」。

**偶尔一次落点不对。** 你离开后，平板的指针被别的鼠标或平板自己的触控板动过，就会这样。回到电脑再滑一次就好。

**同时在用「通用控制」。** 苹果的「通用控制」也是从屏幕边缘把鼠标送到另一台 Mac 或 iPad。平板要放在它没用到的那段边上。如果两边占了同一段，鼠标会随机去其中一边，PadSlide 的菜单里会提示。

**平板上找不到这台 Mac。** 配对时让设置向导一直开着。只有向导开着、又没有平板连着的时候，别的设备才找得到这台 Mac。

**Windows 上平板没有自动连回来。** 在平板的蓝牙设置里点一下电脑的名字。还不行就取消配对，再配一次。

**其他问题。** [提个 issue](../../issues) 并附上日志。Mac 的日志在 `~/Library/Logs/PadSlide.log`，Windows 点「复制诊断信息」。Windows 的内容里有已连接设备的名字和编号，发出来之前先看一眼。

## 做不到的事

- 只能操作平板，看不到平板的画面，也不能共享剪贴板和文件。
- 一次只能操作一台设备。
- 指针速度是在一台平板上测出来的，换别的平板手感可能不同，可以在「指针速度」里调。
- iPad、手机和其他电脑都没有测过。
- Mac 版用到 macOS 未公开的接口来充当蓝牙键盘，系统更新后有可能失效。

## 安全和隐私

- 配对之后，平板会接受这台电脑的点击和打字。只和自己的设备配对，不用了就取消配对。
- PadSlide 只为更新联网：启动时、之后每天一次，打开 GitHub 上[最新版本](../../releases/latest)的地址，在 Mac 上更新时再从那里下载文件。和平时下载东西一样，GitHub 能看到你的 IP 地址和 PadSlide 的版本，在 Mac 上还有系统的版本。除此之外什么都不发送。
- 日志只记连接和滑动，不记你打的字。

## 原理

PadSlide 一直看着鼠标。鼠标移过橙色边缘后，它不再把键鼠操作交给电脑，而是用标准的蓝牙键鼠格式发给平板。

蓝牙鼠标只能说「移动这么多」，平板也不会告诉电脑指针在哪。所以 PadSlide 每次离开平板时，都把指针停在平板的右下角，在那里你看不到它。下次滑过去，只要一步就从右下角移到该去的位置。之后它把每次移动加起来，就知道你什么时候移回了边缘。刚连上后的第一次，指针要先去一趟右下角，会慢一点点。

滑动逻辑有 Swift 和 Rust 两份。编译 Windows 版时，会重放 Mac 版录下的操作，任何一步不一致就报错。

## 自己编译

两个版本都在 Mac 上编译，需要 Xcode。先编 Mac 版，因为 Windows 版要用它的图标和录下的操作。

```sh
SIGN_ID=- sh mac/build.sh dmg    # 测试、编译，在 dist/ 生成 .dmg

brew install mingw-w64
rustup target add x86_64-pc-windows-gnu
sh win/build.sh                  # 测试、编译，在 dist/ 生成 .zip
```

`SIGN_ID=-` 表示签名不属于任何人。这样每次重编后都要重新允许「辅助功能」，软件也不能自己更新。想避免这两点，运行一次 `sh mac/certificate.sh`，以后去掉 `SIGN_ID`。证书留在你的钥匙串里，不带你的名字。没有这张证书时，会改用你的 Apple Development 证书（如果有）。那种签名里有你的 Apple 账号邮箱，不要发给别人。

要发布一个版本：把版本号写进 `VERSION`，提交，再运行 `sh release.sh NOTES.md`。它会从一份干净的副本编译两个版本，核对签名和版本号，并在文件、提交记录和安装包里查找个人内容。加上 `--publish` 才会传到 GitHub。如果你要发布自己的版本，记得改掉 `mac/Update.swift` 和 `win/src/update.rs` 里的地址。

| 路径 | 内容 |
|---|---|
| `mac/Core.swift`、`mac/Layout.swift` | 滑动和排列的逻辑，不调用系统接口 |
| `mac/BTLink.m` | Mac 的蓝牙连接 |
| `mac/App.swift`、`mac/Arrange.swift` | 菜单、接管键鼠、排列窗口 |
| `mac/Steps.swift`、`mac/Setup.swift` | 设置向导的三步，和向导窗口 |
| `mac/Update.swift`、`win/src/update.rs` | 更新。版本号的规则在 `mac/Release.swift` 和 `win/src/release.rs` |
| `mac/Words.swift`、`win/src/words.rs` | 界面上的全部文字，中英文都在这里 |
| `win/src/engine.rs`、`win/src/layout.rs` | 同一套逻辑的 Rust 版 |
| `win/src/ble.rs`、`win/src/capture.rs` | Windows 的蓝牙服务和接管键鼠 |

## 致谢

- [oneCursor](https://github.com/mahendra-shah/oneCursor)（MIT）：Mac 版的连接顺序
- [BlueShare](https://github.com/giagar5/BlueShare)（Apache-2.0）：Windows 版蓝牙服务的结构
- [windows-ble-hid](https://github.com/abhishek-raj/windows-ble-hid)（MIT）：Windows 版的发送节奏和连接检查

## 许可证

PadSlide 用 [MIT 许可证](LICENSE)发布。致谢里的项目仍按各自的许可证，原文在 [licenses/](licenses/) 里。
