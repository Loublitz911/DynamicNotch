#!/bin/zsh
# Baut "Dynamic Notch.app" nach build/. Mit --install wird sie in den Programme-Ordner kopiert und gestartet.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Dynamic Notch.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Programm
swiftc -O -swift-version 5 -target arm64-apple-macos14.0 \
  -parse-as-library Sources/*.swift -o "$APP/Contents/MacOS/DynamicNotch"

# Helfer für "Jetzt läuft" (wird in /usr/bin/perl geladen)
clang -dynamiclib -fobjc-arc -O2 -target arm64-apple-macos14.0 -framework Foundation -framework AppKit \
  Helper/NowPlaying.m -o "$APP/Contents/Resources/NowPlaying.dylib"
cp Helper/nowplaying.pl "$APP/Contents/Resources/"

# App-Symbol
swiftc -swift-version 5 make_icon.swift -o build/make_icon
build/make_icon build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Gebaut: $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x DynamicNotch 2>/dev/null && sleep 1 || true
  rm -rf "/Applications/Dynamic Notch.app"
  ditto "$APP" "/Applications/Dynamic Notch.app"
  open "/Applications/Dynamic Notch.app"
  echo "Installiert: /Applications/Dynamic Notch.app"
fi
