#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
xcrun swift build --package-path "$root" -c release
bin="$(xcrun swift build --package-path "$root" -c release --show-bin-path)"
app="$root/build/Quick Label.app"
iconset="$root/.build/QuickLabel.iconset"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/QuickLabel" "$app/Contents/MacOS/QuickLabel"
cp "$root/Resources/Info.plist" "$app/Contents/Info.plist"
ditto "$bin/QuickLabel_QuickLabelCore.bundle" "$app/Contents/Resources/QuickLabel_QuickLabelCore.bundle"
chmod +x "$app/Contents/MacOS/QuickLabel"
rm -rf "$iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
    sips -s format png -z "$size" "$size" "$root/Resources/QuickLabelIcon.png" \
        --out "$iconset/icon_${size}x${size}.png" >/dev/null
    double_size=$((size * 2))
    sips -s format png -z "$double_size" "$double_size" "$root/Resources/QuickLabelIcon.png" \
        --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/QuickLabel.icns"
rm -rf "$iconset"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
plutil -lint "$app/Contents/Info.plist"
printf 'Built: %s\n' "$app"
