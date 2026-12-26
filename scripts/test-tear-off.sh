#!/bin/zsh
# Builds and runs scripts/tear-off-tests.swift against every Isle source: a
# face dragged off its tile onto an island of its own, and put back. The
# windows are transparent and never activate or take keys; nothing is shown.
# A folder as the argument gets a PNG of each state.
set -e
ROOT=${0:A:h:h}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/isle-tear-off.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
cp $ROOT/scripts/tear-off-tests.swift $OUT/main.swift
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
SRCS=("${(@f)$(find $ROOT/Isle -name '*.swift' ! -name 'IsleApp.swift')}")
xcrun swiftc -swift-version 5 -Onone -D DEBUG -parse-as-library -target arm64-apple-macos14.0 -module-name Isle -suppress-warnings \
  $SRCS $OUT/main.swift -o $OUT/run
$OUT/run "$@"
