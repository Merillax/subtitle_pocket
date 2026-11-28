#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then echo 'This application requires macOS 14+.' >&2; exit 1; fi
if ! xcode-select -p >/dev/null 2>&1; then echo 'Run xcode-select --install first.' >&2; exit 1; fi
swift test
swift build -c release --product SubtitlePocket
BIN="$(swift build -c release --show-bin-path)/SubtitlePocket"
APP="$PWD/dist/SubtitlePocket.app"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/SubtitlePocket"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SubtitlePocket</string>
<key>CFBundleIdentifier</key><string>local.subtitlepocket.app</string>
<key>CFBundleName</key><string>SubtitlePocket</string>
<key>CFBundleDisplayName</key><string>SubtitlePocket</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "Built: $APP"
echo 'Move the app to Applications before granting screen recording permission.'
open -R "$APP"
