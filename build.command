#!/bin/bash
# Builds two things in this folder:
#   Sage Dial.app   – live desktop wallpaper with a menu bar item (opened at the end)
#   Sage Dial.saver – screensaver (double-click it to install; macOS asks first)
set -euo pipefail
cd "$(dirname "$0")"

# Oldest macOS supported; built for both Apple and Intel chips.
min_os="26.0"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# 1) Desktop app
app="Sage Dial.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
for arch in arm64 x86_64; do
  xcrun swiftc -O -target "$arch-apple-macos$min_os" \
    -framework AppKit -framework WebKit -framework CoreLocation main.swift -o "$tmp/app-$arch"
done
lipo -create "$tmp/app-arm64" "$tmp/app-x86_64" -output "$app/Contents/MacOS/SageDial"
cp SageDial.html "$app/Contents/Resources/"
cp Settings.html "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SageDial</string>
<key>CFBundleIdentifier</key><string>com.sagedial.wallpaper</string>
<key>CFBundleName</key><string>Sage Dial</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>2</string>
<key>CFBundleShortVersionString</key><string>2.0</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSLocationUsageDescription</key><string>Sage Dial uses your location to show the right sunrise, sunset and weather on the clock.</string>
<key>NSLocationWhenInUseUsageDescription</key><string>Sage Dial uses your location to show the right sunrise, sunset and weather on the clock.</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"

# 2) Screensaver
saver="Sage Dial.saver"
mkdir -p "$saver/Contents/MacOS" "$saver/Contents/Resources"
for arch in arm64 x86_64; do
  xcrun swiftc -O -target "$arch-apple-macos$min_os" -module-name SageDialSaver -emit-library \
    -framework AppKit -framework ScreenSaver -framework WebKit \
    saver.swift -o "$tmp/saver-$arch"
done
lipo -create "$tmp/saver-arm64" "$tmp/saver-x86_64" -output "$saver/Contents/MacOS/SageDialSaver"
cp SageDial.html "$saver/Contents/Resources/"
cat > "$saver/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SageDialSaver</string>
<key>CFBundleIdentifier</key><string>com.sagedial.saver</string>
<key>CFBundleName</key><string>Sage Dial</string>
<key>CFBundlePackageType</key><string>BNDL</string>
<key>CFBundleVersion</key><string>2</string>
<key>CFBundleShortVersionString</key><string>2.0</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSPrincipalClass</key><string>SageDialView</string>
</dict></plist>
PLIST
codesign --force --sign - "$saver"


# Restart the wallpaper so the new version is used (SAGE_NO_OPEN=1 builds without starting it)
if [ -z "${SAGE_NO_OPEN:-}" ]; then
  pkill -x SageDial 2>/dev/null || true
  sleep 0.5
  open "$app"
fi

echo
echo "Built: $app and $saver"
echo "To install the screensaver: double-click \"$saver\" in Finder (macOS will ask to install it)."
