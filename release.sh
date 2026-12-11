#!/bin/sh
# Builds, signs and publishes the version named in VERSION as a GitHub release.
set -e
cd "$(dirname "$0")"
VERSION="$(cat VERSION)"
KEY="${SONGBUCKET_KEY:-$HOME/.config/songbucket/update-key}"
[ -f "$KEY" ] || { echo "No signing key at $KEY"; exit 1; }
# A fresh clone has no sharing.json, so use the copy kept next to the key.
if [ ! -f sharing.json ] && [ -f "$HOME/.config/songbucket/sharing.json" ]; then
  cp "$HOME/.config/songbucket/sharing.json" sharing.json
fi
[ -f sharing.json ] || { echo "No sharing.json, so the release could not share songs"; exit 1; }
if grep -qE 'sb_secret_|service_role' sharing.json; then echo "sharing.json holds a secret key"; exit 1; fi
[ -z "$(git status --porcelain)" ] || { echo "Commit your changes first"; exit 1; }
if gh release view "v$VERSION" >/dev/null 2>&1; then echo "v$VERSION is already released; change VERSION"; exit 1; fi
PUBLIC="$(swift sign.swift public "$KEY")"
grep -qF "$PUBLIC" Update.swift || { echo "This key doesn't match the one in Update.swift"; exit 1; }

sh test.sh
sh package.sh
ditto -c -k --keepParent "Song Bucket.app" dist/SongBucket-update.zip
swift sign.swift sign "$KEY" dist/SongBucket-update.zip

git push origin HEAD
gh release create "v$VERSION" --target "$(git rev-parse HEAD)" --title "Song Bucket $VERSION" --generate-notes \
  dist/Song-Bucket.zip dist/SongBucket-update.zip dist/SongBucket-update.zip.sig
