#!/usr/bin/env bash
set -euo pipefail
swift build -c release --arch x86_64
APP="$PWD/build/EC Audio 29.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/ECAudio29 "$APP/Contents/MacOS/ECAudio29"
cp -R Resources/Web "$APP/Contents/Resources/Web"
cp packaging/Info.plist "$APP/Contents/Info.plist"
codesign --force --deep --sign - "$APP"
hdiutil create -volname "EC Audio 29" -srcfolder "$APP" -ov -format UDZO "build/EC-Audio-29-macOS-Intel.dmg"
