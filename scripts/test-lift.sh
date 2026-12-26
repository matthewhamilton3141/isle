#!/bin/zsh
# Builds and runs scripts/lift-tests.swift against every Isle source:
# when the closed island is lifted over the desktops. The
# window is offscreen, transparent and never activates; nothing is shown.
set -e
ROOT=${0:A:h:h}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/isle-lift.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
cp $ROOT/scripts/lift-tests.swift $OUT/main.swift
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
SRCS=("${(@f)$(find $ROOT/Isle -name '*.swift' ! -name 'IsleApp.swift')}")
xcrun swiftc -swift-version 5 -Onone -D DEBUG -parse-as-library -target arm64-apple-macos14.0 -module-name Isle -suppress-warnings \
  $SRCS $OUT/main.swift -o $OUT/run
$OUT/run "$@"
