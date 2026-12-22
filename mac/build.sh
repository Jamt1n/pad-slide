#!/bin/sh
# Test, build and sign PadSlide.app into ./build. macOS ties the permissions to the signature (SIGN_ID).
set -eu
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
mkdir -p build/PadSlide.app/Contents/MacOS
xcrun swiftc -O -swift-version 5 -parse-as-library Core.swift Tests.swift -o build/tests
build/tests
xcrun clang -fobjc-arc -Wall -Wno-deprecated-declarations -O2 -c BTLink.m -o build/BTLink.o
xcrun swiftc -O -swift-version 5 -parse-as-library -import-objc-header BTLink.h Core.swift App.swift build/BTLink.o \
  -framework Cocoa -framework Carbon -framework IOBluetooth -framework CoreBluetooth -o build/PadSlide.app/Contents/MacOS/PadSlide
cat > build/PadSlide.app/Contents/Info.plist <<'PL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.padslide.app</string>
<key>CFBundleName</key><string>PadSlide</string>
<key>CFBundleExecutable</key><string>PadSlide</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSUIElement</key><true/>
<key>NSBluetoothAlwaysUsageDescription</key><string>让平板把这台 Mac 当成蓝牙键盘和鼠标。</string>
</dict></plist>
PL
# A stable identity keeps the permissions across rebuilds; ad hoc ("-") works too but they must then be granted again.
codesign --force --sign "${SIGN_ID:--}" --identifier local.padslide.app build/PadSlide.app
