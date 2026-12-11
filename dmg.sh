#!/bin/sh
# Wraps the built app in a drag-to-Applications disk image.
#   sh dmg.sh [path/to/Song Bucket.app] [output.dmg]
# Finder arranges the window, so macOS may ask once to let your terminal control Finder.
set -e
cd "$(dirname "$0")"
APP="${1:-Song Bucket.app}"
OUT="${2:-dist/Song-Bucket.dmg}"
VOLUME="Song Bucket"
[ -d "$APP" ] || { echo "No app at $APP; run build.sh first"; exit 1; }
[ ! -e "/Volumes/$VOLUME" ] || { echo "Eject the open '$VOLUME' disk first"; exit 1; }

TMP="$(mktemp -d)"
trap '[ -e "/Volumes/$VOLUME" ] && hdiutil detach "/Volumes/$VOLUME" -quiet -force; rm -rf "$TMP"' EXIT
mkdir -p "$TMP/root/.background" "$(dirname "$OUT")"
ditto "$APP" "$TMP/root/Song Bucket.app"
ln -s /Applications "$TMP/root/Applications"
swift dmg-background.swift 1 "$TMP/bg.png"
swift dmg-background.swift 2 "$TMP/bg@2x.png"
tiffutil -cathidpicheck "$TMP/bg.png" "$TMP/bg@2x.png" -out "$TMP/root/.background/background.tiff" >/dev/null

hdiutil create -quiet -srcfolder "$TMP/root" -volname "$VOLUME" -fs HFS+ -format UDRW "$TMP/rw.dmg"
hdiutil attach "$TMP/rw.dmg" -quiet -readwrite -noverify -noautoopen
# Switching view away and back makes Finder record icon view rather than your usual one.
osascript <<OSA
tell application "Finder"
  tell disk "$VOLUME"
    open
    delay 1
    set current view of container window to column view
    delay 1
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {200, 120, 840, 568}
    set opts to icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "Song Bucket.app" of container window to {170, 205}
    set position of item "Applications" of container window to {470, 205}
    close
    open
    delay 1
    set bounds of container window to {200, 120, 841, 569}
    set bounds of container window to {200, 120, 840, 568}
    delay 2
    set b to bounds of container window
    set seen to (current view of container window as text) & " " & ((item 3 of b) - (item 1 of b)) & "x" & ((item 4 of b) - (item 2 of b))
    close
    return seen
  end tell
end tell
OSA
# Finder writes the layout a few seconds after the window closes.
for TRY in 1 2 3 4 5 6 7 8 9 10 11 12; do
  [ -f "/Volumes/$VOLUME/.DS_Store" ] && break
  sleep 1
done
sleep 3
sync
[ -f "/Volumes/$VOLUME/.DS_Store" ] || { echo "Finder didn't save the window layout"; exit 1; }
hdiutil detach "/Volumes/$VOLUME" -quiet
rm -f "$OUT"
hdiutil convert "$TMP/rw.dmg" -quiet -format UDZO -o "$OUT"
echo "Made $OUT"
