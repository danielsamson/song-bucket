#!/bin/sh
# Releases a new version: tests, builds, signs, writes the changelog, tags and publishes.
#
#   sh release.sh              next patch version   (0.2.0 -> 0.2.1)  fixes
#   sh release.sh minor        next minor version   (0.2.0 -> 0.3.0)  new features
#   sh release.sh major        next major version   (0.2.0 -> 1.0.0)
#   sh release.sh 1.4.0        exactly that version
#   add --dry-run to build and preview the notes without changing or publishing anything
#
# Release notes are the commit subjects since the last tag, so write them for users.
set -e
cd "$(dirname "$0")"

BUMP=patch
DRY=
for ARG in "$@"; do
  case "$ARG" in
    --dry-run) DRY=1 ;;
    patch|minor|major|[0-9]*.[0-9]*.[0-9]*) BUMP="$ARG" ;;
    *) echo "Usage: sh release.sh [patch|minor|major|X.Y.Z] [--dry-run]"; exit 2 ;;
  esac
done
fail() { echo "$1"; exit 1; }

[ "$(git branch --show-current)" = main ] || fail "Switch to main first"
[ -z "$(git status --porcelain)" ] || fail "Commit your changes first"
git fetch -q --tags origin main
git merge-base --is-ancestor origin/main HEAD || fail "GitHub has commits you don't; run: git pull"

LAST="$(git tag -l 'v*' --sort=-v:refname | head -1)"
[ -n "$LAST" ] || fail "No earlier version tag found"
IFS=. read -r MAJOR MINOR PATCH <<VERSIONS
${LAST#v}
VERSIONS
case "$BUMP" in
  patch) VERSION="$MAJOR.$MINOR.$((PATCH + 1))" ;;
  minor) VERSION="$MAJOR.$((MINOR + 1)).0" ;;
  major) VERSION="$((MAJOR + 1)).0.0" ;;
  *) VERSION="$BUMP" ;;
esac
echo "$VERSION" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || fail "$VERSION isn't a version like 1.2.3"
NEWEST="$(printf '%s\n%s\n' "${LAST#v}" "$VERSION" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
{ [ "$NEWEST" = "$VERSION" ] && [ "$VERSION" != "${LAST#v}" ]; } || fail "$VERSION isn't newer than $LAST"

NOTES="$(git log "$LAST..HEAD" --no-merges --format='- %s')"
[ -n "$NOTES" ] || fail "Nothing new since $LAST"

KEY="${SONGBUCKET_KEY:-$HOME/.config/songbucket/update-key}"
[ -f "$KEY" ] || fail "No signing key at $KEY"
# A fresh clone has no sharing.json, so use the copy kept next to the key.
if [ ! -f sharing.json ] && [ -f "$HOME/.config/songbucket/sharing.json" ]; then
  cp "$HOME/.config/songbucket/sharing.json" sharing.json
fi
[ -f sharing.json ] || fail "No sharing.json, so the release could not share songs"
if grep -qE 'sb_secret_|service_role' sharing.json; then fail "sharing.json holds a secret key"; fi
PUBLIC="$(swift sign.swift public "$KEY")"
grep -qF "$PUBLIC" Update.swift || fail "This key doesn't match the one in Update.swift"

echo "Releasing $VERSION (last was ${LAST#v})"
# Everything that can fail happens before git or GitHub is touched.
sh test.sh
VERSION="$VERSION" sh package.sh
ditto -c -k --keepParent "Song Bucket.app" dist/SongBucket-update.zip
swift sign.swift sign "$KEY" dist/SongBucket-update.zip
printf '%s\n' "$NOTES" > dist/notes.md

if [ -n "$DRY" ]; then
  echo "Dry run: would release v$VERSION with these notes:"
  cat dist/notes.md
  exit 0
fi

echo "$VERSION" > VERSION
{
  printf '# Changelog\n\n## %s - %s\n\n' "$VERSION" "$(date +%Y-%m-%d)"
  cat dist/notes.md
  sed '1{/^# Changelog$/d;}' CHANGELOG.md
} > dist/CHANGELOG.md
cp dist/CHANGELOG.md CHANGELOG.md
git add VERSION CHANGELOG.md
git commit -q -m "Release $VERSION"
git tag -a "v$VERSION" -m "Song Bucket $VERSION"
git push -q --atomic origin main "v$VERSION"
gh release create "v$VERSION" --verify-tag --title "Song Bucket $VERSION" --notes-file dist/notes.md \
  dist/Song-Bucket.dmg dist/SongBucket-update.zip dist/SongBucket-update.zip.sig ||
  fail "The tag is pushed but the release failed. Retry with:
gh release create v$VERSION --verify-tag --notes-file dist/notes.md dist/Song-Bucket.dmg dist/SongBucket-update.zip dist/SongBucket-update.zip.sig"

# Tell the database, so running apps notice within seconds. Best effort: apps also check GitHub every few hours.
REF="$(python3 -I -c 'import json,os,re; u=json.load(open(os.path.expanduser("~/.config/songbucket/sharing.json")))["url"]; print(re.match(r"https://([a-z0-9]+)\.supabase\.co", u).group(1))' 2>/dev/null || true)"
if [ -n "$REF" ] && npx --yes supabase@latest db query --remote="$REF" \
  "insert into public.app_info (key, value) values ('latest_version', '$VERSION') on conflict (key) do update set value = excluded.value;" --yes >/dev/null 2>&1; then
  echo "Told the database about $VERSION."
else
  echo "Couldn't tell the database about $VERSION; running apps will find it through GitHub within a few hours."
fi
