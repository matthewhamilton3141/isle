#!/bin/zsh
# Builds and runs scripts/prompt-bar-tests.swift against every Isle source:
# starting a Claude session from the island. No session is started: `claude`
# is a stub in a scratch folder, and the shells run with a scratch home. The
# window is offscreen, transparent and never activates; nothing is shown.
# A folder as the argument gets a PNG of each state.
set -e
ROOT=${0:A:h:h}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/isle-prompt-bar.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
cp $ROOT/scripts/prompt-bar-tests.swift $OUT/main.swift
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
SRCS=("${(@f)$(find $ROOT/Isle -name '*.swift' ! -name 'IsleApp.swift')}")
xcrun swiftc -swift-version 5 -Onone -D DEBUG -parse-as-library -target arm64-apple-macos14.0 -module-name Isle -suppress-warnings \
  $SRCS $OUT/main.swift -o $OUT/run
$OUT/run "$@"
