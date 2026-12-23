<p align="center"><img src="docs/icon.png" width="112" alt="PadSlide icon"></p>

<h1 align="center">PadSlide</h1>

<p align="center">
  Use your computer's mouse and keyboard on your Android tablet.<br>
  Push the pointer past the edge of the screen, and it moves onto the tablet.
</p>

<p align="center">
  <a href="../../releases/latest"><b>Download</b></a> ·
  <a href="#install">Install</a> ·
  <a href="#troubleshooting">Troubleshooting</a> ·
  <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/arrange-dark.png">
    <img src="docs/arrange-light.png" width="620" alt="The Arrange window. A grey tablet touches the right side of a blue display, and an orange line marks where the pointer can cross.">
  </picture>
</p>

- **No app on the tablet.** PadSlide presents your computer as a Bluetooth mouse and keyboard. You need no cable, no Wi-Fi, no root, and no USB debugging.
- **Any side of any display.** Drag the tablet to where it really stands, as you do with a second monitor. The pointer crosses where the line is orange.
- **An even pointer speed.** Android accelerates a mouse that moves fast. PadSlide calculates that acceleration and cancels it before it sends each movement.
- **Copy and paste keys that match.** On a Mac, the left Command key acts as Ctrl on the tablet, so Command+C and Command+V work there.
- **A way back from anywhere.** Press the left Ctrl key three times. PadSlide also returns by itself when the connection drops or the Mac locks.

## Status

PadSlide is new, and it has been tested on little hardware.

| | Mac | Windows |
|---|---|---|
| **Tested** | macOS 26.6 on Apple silicon, with one Android 16 tablet | **Not yet on a real PC.** Only the window and the crossing logic have run, in Wine |
| **Needs** | macOS 13 or later | Windows 10 version 2004 or later, or Windows 11 |
| **Bluetooth** | Classic | Low energy. The adapter must support the *peripheral role*, and PadSlide tells you if it does not |
| **Permissions** | Bluetooth, Accessibility | None |

If you run it on Windows, on an Intel Mac, or with another tablet, please [open an issue](../../issues) and say how it went.

## Install

Download the file for your computer from [the latest release](../../releases/latest). Neither file has a paid developer signature, so your system warns you once.

**Mac**

1. Open the `.dmg` file and drag PadSlide into **Applications**.
2. Open PadSlide. If macOS blocks it, go to **System Settings > Privacy & Security** and click **Open Anyway**.
3. Allow **Bluetooth** and **Accessibility** when macOS asks.
4. In the tablet's Bluetooth settings, pair with this Mac.
5. In the **Arrange** window, choose the tablet, check its resolution, and drag it into place.

**Windows**

1. Unzip the file and run `PadSlide.exe`. If Windows blocks it, click **More info > Run anyway**.
2. In the tablet's Bluetooth settings, tap the name of this PC to pair.
3. In the **Arrange** window, check the tablet's resolution and drag it into place.

The full guides are [mac/Install.txt](mac/Install.txt) and [win/Guide.txt](win/Guide.txt).

## Use

| To do this | Do this |
|---|---|
| Go to the tablet | Push the pointer firmly against the orange line |
| Come back | Push the other way, past the edge of the tablet |
| Come back when the pointer is stuck | Press the left Ctrl key three times |
| Move the tablet to another side | Click the PadSlide icon, then **Arrange…** |
| Make the pointer slower or faster | Click the PadSlide icon, then **Pointer speed** |
| Switch between English and Chinese | Click the PadSlide icon, then **Language (语言)** |

The icon is in the menu bar on a Mac and in the tray on Windows, where you right-click it.

## Troubleshooting

**The pointer does not cross.** Read the status in the **Arrange** window first. If the tablet is connected, push at a place where the line is orange. On a Mac, also check that PadSlide is on in **System Settings > Privacy & Security > Accessibility**. You cannot cross while a password field is active.

**The pointer lands in the wrong place, or returns too early.** The resolution in the **Arrange** window must match the way you hold the tablet. After you turn the tablet, click **Rotate**.

**The tablet does not reconnect on Windows.** Tap the name of the PC in the tablet's Bluetooth settings. If that fails, unpair the two and pair again.

**Something else.** [Open an issue](../../issues) and attach the log. On a Mac, it is `~/Library/Logs/PadSlide.log`. On Windows, click **Copy diagnostics**. The Windows text includes the names and IDs of connected devices, so read it before you post it.

## Limits

- PadSlide only controls the tablet. It does not show the tablet's screen, and it does not share the clipboard or files.
- It controls one device at a time.
- The pointer speed was measured on one tablet. On another one it may feel different until you change **Pointer speed**.
- iPads, phones, and other computers are untested.
- The Mac app uses private macOS interfaces to act as a Bluetooth keyboard. A macOS update can break it.

## Safety and privacy

- A paired tablet accepts clicks and keystrokes from your computer. Pair only with devices that you own, and unpair a device that you no longer use.
- PadSlide does not connect to the internet.
- The log records connections and crossings. It never records what you type.

## How it works

PadSlide watches the mouse. When you push past an orange edge, it keeps mouse and keyboard events from the computer and sends them to the tablet as standard Bluetooth input reports.

A Bluetooth mouse can only say "move by this much", and the tablet never reports where its pointer is. PadSlide therefore sends the pointer into a corner of the tablet first and moves it to the right place from there. After that, it adds up every movement to know when you push back past the edge.

The crossing logic exists twice, in Swift and in Rust. The Windows build replays sessions recorded from the Mac version and fails if any step differs.

## Build from source

Both versions build on a Mac with Xcode. Build the Mac version first, because the Windows build uses its icons and its recorded sessions.

```sh
SIGN_ID=- sh mac/build.sh dmg    # tests, builds, and writes the .dmg to dist/

brew install mingw-w64
rustup target add x86_64-pc-windows-gnu
sh win/build.sh                  # tests, builds, and writes the .zip to dist/
```

`SIGN_ID=-` makes a signature without your name. macOS then forgets the Accessibility permission after each build. If you have an Apple Development certificate, leave `SIGN_ID` out to keep the permission. That signature contains your Apple ID email, so do not share such a build.

| Path | Contents |
|---|---|
| `mac/Core.swift`, `mac/Layout.swift` | Crossing logic and arrangement, without system calls |
| `mac/BTLink.m` | Bluetooth connection on the Mac |
| `mac/App.swift`, `mac/Arrange.swift` | Menu, event capture, and the **Arrange** window |
| `mac/Words.swift`, `win/src/words.rs` | Every text of the interface, in both languages |
| `win/src/engine.rs`, `win/src/layout.rs` | The same logic in Rust |
| `win/src/ble.rs`, `win/src/capture.rs` | Bluetooth service and event capture on Windows |

## Credits

- [oneCursor](https://github.com/mahendra-shah/oneCursor) (MIT): the order in which the Mac version connects
- [BlueShare](https://github.com/giagar5/BlueShare) (Apache-2.0): the layout of the Bluetooth service on Windows
- [windows-ble-hid](https://github.com/abhishek-raj/windows-ble-hid) (MIT): pacing and connection checks on Windows

## Licence

PadSlide is released under the [MIT licence](LICENSE). The projects listed under Credits keep their own licences, which are in [licenses/](licenses/).
