#!/usr/bin/env bash
set -euo pipefail
# Build reproducible para GitHub Actions en macOS Intel
swift build -c release --arch x86_64
BINARY="$(find .build -type f -path '*/release/ECAudio29' -print -quit)"
if [[ -z "$BINARY" ]]; then
  echo "No se encontró el ejecutable ECAudio29 compilado para Intel." >&2
  exit 1
fi
APP="$PWD/build/EC Audio 29.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build
cp "$BINARY" "$APP/Contents/MacOS/ECAudio29"
cp -R Resources/Web "$APP/Contents/Resources/Web"
cp packaging/Info.plist "$APP/Contents/Info.plist"
codesign --force --deep --sign - "$APP"
hdiutil create -volname "EC Audio 29" -srcfolder "$APP" -ov -format UDZO "build/EC-Audio-29-macOS-Intel.dmg"
