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
3. The **Set Up** window opens. It takes you through three steps and ticks each one off: allow **Bluetooth**, allow **Accessibility**, and pair the tablet.
4. Click **Arrange…**, check the tablet's resolution, and drag it into place.

To open the **Set Up** window again, click the PadSlide icon, then **Set Up…**.

**Windows**

1. Unzip the file and run `PadSlide.exe`. If Windows blocks it, click **More info > Run anyway**.
2. The window tells you how to pair. In the tablet's Bluetooth settings, tap the name of this PC.
3. In the same window, check the tablet's resolution and drag it into place.

The full guides are [mac/Install.txt](mac/Install.txt) and [win/Guide.txt](win/Guide.txt).

## Updates

PadSlide looks for a new version when it starts, and then once a day. To look at once, click the PadSlide icon, then **Check for Updates…**. To stop this, turn off **Check for updates every day** in the same menu.

- **Mac:** a dot on the menu bar icon tells you that a new version is there. Click the icon, then **Update to … and Restart**. PadSlide installs only a version that carries the same signature as your copy. macOS keeps the permissions.
- **Windows:** a notification tells you. The program has no signature to check, so it opens the download page and you replace `PadSlide.exe` yourself.

**From version 0.4 or older,** download the new version by hand, once. On a Mac, you must also allow Bluetooth and Accessibility again, because the signature has changed. If PadSlide is already in the Accessibility list, remove it with the **−** button first.

## Use

| To do this | Do this |
|---|---|
| Go to the tablet | Move the pointer past the orange line |
| Come back | Move it back past the edge of the tablet |
| Come back when the pointer is stuck | Press the left Ctrl key three times |
| Move the tablet to another side | Click the PadSlide icon, then **Arrange…** |
| Make the pointer slower or faster | Click the PadSlide icon, then **Pointer speed** |
| Switch between English and Chinese | Click the PadSlide icon, then **Language (语言)** |

The icon is in the menu bar on a Mac and in the tray on Windows, where you right-click it.

## Troubleshooting

**The pointer does not cross.** Read the status in the **Arrange** window first. If the tablet is connected, cross at a place where the line is orange. On a Mac, also check that PadSlide is on in **System Settings > Privacy & Security > Accessibility**. You cannot cross while a password field is active.

**The pointer lands in the wrong place, or returns too early.** The resolution in the **Arrange** window must match the way you hold the tablet. After you turn the tablet, click **Rotate**.

**The pointer lands in the wrong place once.** This happens when another mouse or the tablet's own touchpad moved the pointer since your last visit. Go back to the computer and cross again.

**You also use Universal Control.** Apple's Universal Control moves the pointer to another Mac or iPad through an edge of the display. Put the tablet at a stretch of the edge that Universal Control does not use. If both use the same stretch, the pointer goes to one or the other, and PadSlide tells you in its menu.

**The tablet does not list this Mac.** Keep the **Set Up** window open while you pair. The Mac can be found only while that window is open and no tablet is connected.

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
- PadSlide connects to the internet only for updates. When it starts, and then once a day, it opens the address of the [latest release](../../releases/latest) on GitHub, and an update on a Mac downloads the file from there. As with every download, GitHub sees your IP address, the version of PadSlide, and on a Mac the version of the system. PadSlide sends nothing else.
- The log records connections and crossings. It never records what you type.

## How it works

PadSlide watches the mouse. When you move past an orange edge, it keeps mouse and keyboard events from the computer and sends them to the tablet as standard Bluetooth input reports.

A Bluetooth mouse can only say "move by this much", and the tablet never reports where its pointer is. PadSlide therefore leaves the pointer in the bottom right corner of the tablet, where you do not see it. When you cross, a single movement takes it from that corner to the right place. After that, PadSlide adds up every movement to know when you move back past the edge. On the first crossing after a connection, the pointer goes to the corner first, which takes a moment.

The crossing logic exists twice, in Swift and in Rust. The Windows build replays sessions recorded from the Mac version and fails if any step differs.

## Build from source

Both versions build on a Mac with Xcode. Build the Mac version first, because the Windows build uses its icons and its recorded sessions.

```sh
SIGN_ID=- sh mac/build.sh dmg    # tests, builds, and writes the .dmg to dist/

brew install mingw-w64
rustup target add x86_64-pc-windows-gnu
sh win/build.sh                  # tests, builds, and writes the .zip to dist/
```

`SIGN_ID=-` makes a signature that belongs to no one. macOS then forgets the Accessibility permission after each build, and the app cannot update itself. To avoid both, run `sh mac/certificate.sh` once and leave `SIGN_ID` out. The certificate stays in your keychain and holds no name. Without it, the build uses your Apple Development certificate if you have one. That signature contains your Apple ID email, so do not share such a build.

To publish a version, write its number into `VERSION`, commit, and run `sh release.sh NOTES.md`. It builds both versions from a clean copy, checks the signature and the version, and looks for personal content in the files, the commits, and the packages. With `--publish`, it also puts them on GitHub. If you publish your own version, change the address in `mac/Update.swift` and `win/src/update.rs`.

| Path | Contents |
|---|---|
| `mac/Core.swift`, `mac/Layout.swift` | Crossing logic and arrangement, without system calls |
| `mac/BTLink.m` | Bluetooth connection on the Mac |
| `mac/App.swift`, `mac/Arrange.swift` | Menu, event capture, and the **Arrange** window |
| `mac/Steps.swift`, `mac/Setup.swift` | The set-up steps, and the **Set Up** window |
| `mac/Update.swift`, `win/src/update.rs` | Updates. The version rules are in `mac/Release.swift` and `win/src/release.rs` |
| `mac/Words.swift`, `win/src/words.rs` | Every text of the interface, in both languages |
| `win/src/engine.rs`, `win/src/layout.rs` | The same logic in Rust |
| `win/src/ble.rs`, `win/src/capture.rs` | Bluetooth service and event capture on Windows |

## Credits

- [oneCursor](https://github.com/mahendra-shah/oneCursor) (MIT): the order in which the Mac version connects
- [BlueShare](https://github.com/giagar5/BlueShare) (Apache-2.0): the layout of the Bluetooth service on Windows
- [windows-ble-hid](https://github.com/abhishek-raj/windows-ble-hid) (MIT): pacing and connection checks on Windows

## Licence

PadSlide is released under the [MIT licence](LICENSE). The projects listed under Credits keep their own licences, which are in [licenses/](licenses/).
