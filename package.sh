#!/bin/sh
# Builds the app and zips it with instructions, ready to send to a friend.
set -e
cd "$(dirname "$0")"
sh build.sh
rm -rf dist
mkdir -p "dist/Song Bucket"
ditto "Song Bucket.app" "dist/Song Bucket/Song Bucket.app"
cat > "dist/Song Bucket/How to open.txt" <<'TXT'
Song Bucket: songs from your friends that disappear after 7 days.
Needs macOS 14 or newer, and Spotify or Apple Music.

OPENING IT THE FIRST TIME
1. Drag "Song Bucket" into your Applications folder and double-click it.
2. macOS will say it can't verify the app. Click Done (not Move to Bin).
   This happens because the app isn't registered with Apple.
3. Open System Settings > Privacy & Security, scroll down, and click
   "Open Anyway" next to Song Bucket. Confirm.
Only do this if you got the file from someone you trust.

JOINING
- Enter your name, pick Spotify or Apple Music, paste the invite
  message or code you were sent, click Join, then Get Started.
- The app lives in the menu bar at the top of the screen (little bucket).

UPDATES
- When a new version is out, click Update in the panel. This only works
  once the app is in your Applications folder.

USING IT
- Drag a song from Spotify onto the bucket icon.
- Or copy a song link (Share > Copy Link), open the bucket, press Cmd+V.
- In more than one bucket? Switch with the names at the top. When
  dragging, let go over the bucket you want. Add or leave buckets
  from the gear.
- Click a cover to play it. The first time Spotify is used, allow
  Song Bucket to control Spotify.
TXT
(cd dist && ditto -c -k --keepParent "Song Bucket" "Song-Bucket.zip")
echo "Made dist/Song-Bucket.zip"
