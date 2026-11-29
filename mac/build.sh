#!/bin/zsh
# Build Dove Sono.app (universal: Apple Silicon + Intel) and, with --install,
# copy it to ~/Applications. With --zip, also write build/DoveSono-mac.zip.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Dove Sono.app"
SHARED="../shared"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" \
    -framework Cocoa -framework IOKit -framework ServiceManagement \
    -o "build/DoveSono-$arch" Sources/main.swift
done
lipo -create -output "$APP/Contents/MacOS/DoveSono" build/DoveSono-arm64 build/DoveSono-x86_64
rm build/DoveSono-arm64 build/DoveSono-x86_64

cp Info.plist "$APP/Contents/Info.plist"
cp -R "$SHARED/scenes" "$APP/Contents/Resources/scenes"
cp "$SHARED/presets.json" "$APP/Contents/Resources/presets.json"
codesign --force --sign - "$APP"
echo "Built $APP"

for opt in "$@"; do
  case "$opt" in
    --install)
      mkdir -p "$HOME/Applications"
      pkill -x DoveSono 2>/dev/null || true
      rm -rf "$HOME/Applications/Dove Sono.app"
      cp -R "$APP" "$HOME/Applications/"
      echo "Installed to ~/Applications/Dove Sono.app"
      ;;
    --zip)
      ditto -c -k --keepParent "$APP" build/DoveSono-mac.zip
      echo "Wrote build/DoveSono-mac.zip"
      ;;
  esac
done
