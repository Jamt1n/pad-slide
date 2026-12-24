#!/bin/sh
# Test, build and sign PadSlide.app into ./build. `build.sh dmg` also makes ../dist/PadSlide-<version>-mac.dmg.
# macOS ties the permissions to the signature, so the same identity is used every time: the release certificate
# (certificate.sh), else an Apple Development certificate, else none.
set -eu
cd "$(dirname "$0")"
VERSION=$(cat ../VERSION)
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
ids=$(security find-identity -p codesigning)
SIGN_ID=${SIGN_ID:-$(echo "$ids" | awk '/"PadSlide Release"/ {print $2; exit}')}
SIGN_ID=${SIGN_ID:-$(echo "$ids" | awk '/Apple Development/ {print $2; exit}')}
APP=build/PadSlide.app
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
xcrun swiftc -O -swift-version 5 -parse-as-library Layout.swift Words.swift Steps.swift Release.swift Core.swift Tests.swift -o build/tests
build/tests
for arch in arm64 x86_64; do (                        # Apple silicon and Intel, macOS 13 and later
  t="$arch-apple-macos13.0"
  xcrun clang -target $t -fobjc-arc -Wall -Wno-deprecated-declarations -O2 -c BTLink.m -o build/BTLink-$arch.o
  xcrun swiftc -target $t -O -swift-version 5 -parse-as-library -import-objc-header BTLink.h Layout.swift Words.swift Steps.swift Release.swift Core.swift Arrange.swift Setup.swift Update.swift App.swift build/BTLink-$arch.o \
    -framework Cocoa -framework Carbon -framework IOBluetooth -framework CoreBluetooth -framework ServiceManagement -o build/PadSlide-$arch ) & pids="${pids:-} $!"; done
for p in $pids; do wait $p; done
lipo -create build/PadSlide-arm64 build/PadSlide-x86_64 -output $APP/Contents/MacOS/PadSlide
if [ ! -f build/PadSlide.icns ]; then
  mkdir -p build/PadSlide.iconset; xcrun swift ../icon.swift build
  for s in 16 32 128 256 512; do cp build/icon_$s.png build/PadSlide.iconset/icon_${s}x$s.png; cp build/icon_$((s*2)).png build/PadSlide.iconset/icon_${s}x$s@2x.png; done
  iconutil -c icns build/PadSlide.iconset -o build/PadSlide.icns
fi
cp build/PadSlide.icns $APP/Contents/Resources/
cat > $APP/Contents/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleIdentifier</key><string>local.padslide.app</string>
<key>CFBundleName</key><string>PadSlide</string>
<key>CFBundleExecutable</key><string>PadSlide</string>
<key>CFBundleIconFile</key><string>PadSlide</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSBluetoothAlwaysUsageDescription</key><string>PadSlide acts as a Bluetooth keyboard and mouse for your tablet.</string>
</dict></plist>
PL
# The Bluetooth prompt is macOS's own, so it follows the system language.
for l in en zh-Hans; do mkdir -p $APP/Contents/Resources/$l.lproj; done
usage() { printf 'NSBluetoothAlwaysUsageDescription = "%s";\n' "$1"; }
usage 'PadSlide acts as a Bluetooth keyboard and mouse for your tablet.' > $APP/Contents/Resources/en.lproj/InfoPlist.strings
usage '让平板把这台 Mac 当成蓝牙键盘和鼠标。' > $APP/Contents/Resources/zh-Hans.lproj/InfoPlist.strings
codesign --force --sign "${SIGN_ID:--}" --identifier local.padslide.app $APP
[ "${1:-}" = dmg ] || exit 0
mkdir -p ../dist build/dmg; ditto $APP build/dmg/PadSlide.app; ln -sfn /Applications build/dmg/Applications; cp Install.txt 安装说明.txt build/dmg/; ditto ../licenses build/dmg/licenses; cp ../LICENSE build/dmg/licenses/PadSlide-LICENSE.txt
hdiutil create -quiet -ov -volname PadSlide -srcfolder build/dmg -format UDZO "../dist/PadSlide-$VERSION-mac.dmg"
ls -l ../dist
