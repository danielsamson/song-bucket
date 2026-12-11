#!/bin/sh
set -e
cd "$(dirname "$0")"
APP="Song Bucket.app"
VERSION="${VERSION:-$(cat VERSION)}"
mkdir -p "$APP/Contents/MacOS"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
for ARCH in arm64 x86_64; do   # Apple silicon and Intel
  swiftc -O -target $ARCH-apple-macos14.0 -parse-as-library \
    Core.swift Share.swift Update.swift Model.swift UI.swift Logos.swift NowPlaying.swift Notifier.swift LoginItem.swift Listening.swift Motion.swift MenuIcon.swift App.swift -o "$TMP/$ARCH"
done
lipo -create "$TMP/arm64" "$TMP/x86_64" -output "$APP/Contents/MacOS/SongBucket"

mkdir -p "$APP/Contents/Resources" "$TMP/AppIcon.iconset"
swift icon.swift "$TMP/icon.png"
for S in 16 32 128 256 512; do
  sips -z $S $S "$TMP/icon.png" --out "$TMP/AppIcon.iconset/icon_${S}x${S}.png" >/dev/null
  sips -z $((S * 2)) $((S * 2)) "$TMP/icon.png" --out "$TMP/AppIcon.iconset/icon_${S}x${S}@2x.png" >/dev/null
done
iconutil -c icns "$TMP/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SongBucket</string>
<key>CFBundleIdentifier</key><string>local.songbucket</string>
<key>CFBundleName</key><string>Song Bucket</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Song Bucket asks Spotify to play the song you click, and Spotify or Music which song is playing so you can share it.</string>
</dict></plist>
PLIST
if [ -f sharing.json ]; then
  mkdir -p "$APP/Contents/Resources"
  cp sharing.json "$APP/Contents/Resources/"
fi
codesign --force -s - "$APP"
