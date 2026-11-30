#!/bin/zsh
# Compile Clawdping.app (app barre de menus + hook), binaire universel Apple Silicon + Intel, dans ./build.noindex
set -euo pipefail
cd "$(dirname "$0")"
APP=build.noindex/Clawdping.app
OBJ=build.noindex/obj
rm -rf "$APP" "$OBJ"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$OBJ"
cp Info.plist "$APP/Contents/Info.plist"
[[ -f Resources/AppIcon.icns ]] || swift Tools/make-icon.swift .
cp Resources/AppIcon.icns Resources/*.wav "$APP/Contents/Resources/"
for arch in arm64 x86_64; do
  FLAGS=(-O -swift-version 5 -target $arch-apple-macos13.0)
  swiftc "${FLAGS[@]}" Sources/App/*.swift -o "$OBJ/Clawdping-$arch"
  swiftc "${FLAGS[@]}" Sources/Hook/main.swift -o "$OBJ/clawdping-hook-$arch"
done
lipo -create "$OBJ"/Clawdping-* -output "$APP/Contents/MacOS/Clawdping"
lipo -create "$OBJ"/clawdping-hook-* -output "$APP/Contents/MacOS/clawdping-hook"
rm -rf "$OBJ"
codesign --force --deep -s - "$APP" >/dev/null
echo "OK → $APP"
