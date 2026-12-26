#!/bin/zsh
# Builds and runs scripts/reply-toggle-tests.swift against every Isle source:
# the reply field clicked open and away from at many speeds. The window is
# transparent and never takes the keyboard; nothing is shown.
set -e
ROOT=${0:A:h:h}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/isle-reply-toggle.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
cp $ROOT/scripts/reply-toggle-tests.swift $OUT/main.swift
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
SRCS=("${(@f)$(find $ROOT/Isle -name '*.swift' ! -name 'IsleApp.swift')}")
xcrun swiftc -swift-version 5 -Onone -D DEBUG -parse-as-library -target arm64-apple-macos14.0 -module-name Isle -suppress-warnings \
  $SRCS $OUT/main.swift -o $OUT/run
$OUT/run "$@"
