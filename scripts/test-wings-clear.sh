#!/bin/zsh
# Builds and runs scripts/wings-clear-tests.swift against every Isle source:
# nothing drawn under the camera in any fixture, and the faces going round.
# The windows are transparent and never activate or take keys; nothing is
# shown. A folder as the argument gets a PNG of each failure.
set -e
ROOT=${0:A:h:h}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/isle-wings-clear.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
cp $ROOT/scripts/wings-clear-tests.swift $OUT/main.swift
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
SRCS=("${(@f)$(find $ROOT/Isle -name '*.swift' ! -name 'IsleApp.swift')}")
xcrun swiftc -swift-version 5 -Onone -D DEBUG -parse-as-library -target arm64-apple-macos14.0 -module-name Isle -suppress-warnings \
  $SRCS $OUT/main.swift -o $OUT/run
pids=()
for n in 0 1 2 3 4 5; do $OUT/run $n 6 "$@" & pids+=($!); done
failed=0
for pid in $pids; do wait $pid || failed=1; done
exit $failed
