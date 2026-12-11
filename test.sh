#!/bin/sh
set -e
cd "$(dirname "$0")"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
swiftc -parse-as-library Core.swift Share.swift Update.swift NowPlaying.swift Notifier.swift Listening.swift Tests.swift -o "$OUT/tests"
"$OUT/tests"
