#!/bin/sh
# Builds the app and the drag-to-install disk image people download.
set -e
cd "$(dirname "$0")"
sh build.sh
rm -rf dist
sh dmg.sh "Song Bucket.app" dist/Song-Bucket.dmg
