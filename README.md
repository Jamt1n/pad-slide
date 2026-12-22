# PadSlide

把电脑的鼠标推过屏幕边缘，就能直接操作旁边的安卓平板，键盘也跟着过去。走蓝牙，**平板不用装任何东西**。

- 像系统的显示器「排列」一样，把平板拖到实际摆放的位置，上下左右都行。橙色的线就是鼠标能滑过去的地方。
- 往回推就回到电脑。卡住时连按三下左 Ctrl，一定能回来。

## 支持情况

| | Mac 版 | Windows 版 |
|---|---|---|
| 系统 | macOS 13 以上 | Windows 10（2004 以上）、Windows 11 |
| 蓝牙 | 经典蓝牙，用到 macOS 未公开的接口 | 低功耗蓝牙，适配器要支持「外设模式」，打开软件会显示行不行 |
| 权限 | 蓝牙、辅助功能 | 无 |
| 验证到哪 | macOS 26.6 + 一台 Android 16 平板实测可用 | **还没在真的 Windows 电脑上跑过**，只在 Wine 里测过界面和滑动逻辑 |

指针速度按这台测试平板校准，换别的设备可能不准，可以在菜单里调。控制另一台电脑没有测过。

## 安装

在 Releases 里下载。两个安装包都没有做开发者认证，第一次打开会被系统拦一下：

- **Mac**：拖进「应用程序」打开，再到「系统设置 → 隐私与安全性」点「仍要打开」。详见 [mac/安装说明.txt](mac/安装说明.txt)。
- **Windows**：解压后双击 `PadSlide.exe`，点「更多信息 → 仍要运行」。详见 [win/使用说明.txt](win/使用说明.txt)。

## 安全

配对之后，这台电脑就能在对方设备上移动鼠标、点击和打字，但看不到对方的屏幕和文件。只和自己的设备配对；不用了就在对方设备上取消配对。日志只记连接和切换，不记按键内容。

## 自己编译

都在 Mac 上完成，需要 Xcode。先编 Mac 版，Windows 版会用它的录制来核对两边逻辑一致。

```sh
sh mac/build.sh dmg      # 测试、编译、签名，生成 dist/PadSlide-0.3-mac.dmg

brew install mingw-w64
rustup target add x86_64-pc-windows-gnu
sh win/build.sh          # 生成 dist/PadSlide-0.3-windows.zip
```

Mac 的权限跟着签名走。钥匙串里有 Apple Development 证书时会自动用它；没有就用临时签名，每次重编后要重新授权。证书签名里带有 Apple 账号邮箱，要发给别人时用 `SIGN_ID=- sh mac/build.sh dmg`。

## 目录

- `mac/`：Swift。`Core.swift`、`Layout.swift` 是纯逻辑，`BTLink.m` 是蓝牙，`Arrange.swift` 是排列窗口
- `win/`：Rust。`engine.rs`、`layout.rs` 是同一套逻辑，`ble.rs` 是蓝牙，`capture.rs` 接管键鼠

## 参考的项目

Windows 版的蓝牙部分参考了 [BlueShare](https://github.com/giagar5/BlueShare)（Apache-2.0）和 [windows-ble-hid](https://github.com/abhishek-raj/windows-ble-hid)（MIT），许可证在 [licenses/](licenses/)。
