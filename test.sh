#!/bin/sh
set -e
cd "$(dirname "$0")"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
swiftc -parse-as-library Core.swift Share.swift NowPlaying.swift Tests.swift -o "$OUT/tests"
"$OUT/tests"
