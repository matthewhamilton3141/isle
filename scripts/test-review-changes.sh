#!/bin/bash
#
# Tests for the files Claude changed, on the Done face: isle-cli adding a line
# to ~/.isle/changed/<session>.jsonl as each edit finishes, counting its lines
# from the patch in the tool's response, and what clears it; then the app's
# side, built from scripts/review-changes-tests.swift with every Isle source.
# The payloads have the shape Claude Code 2.1.358 sent for real edits. Run the
# way Claude Code runs the hooks, under a scratch HOME, so nothing touches
# ~/.isle. The island is transparent and no file is opened.
#
# Usage: scripts/test-review-changes.sh [folder for pictures]
#
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CLI="$ROOT/integration/claude-code-hooks/isle-cli"
OUT="$(mktemp -d "${TMPDIR:-/tmp}/isle-review.XXXXXX")"
trap 'rm -rf "$OUT"' EXIT
H="$OUT/home"; mkdir -p "$H/.isle"
F="$H/.isle/changed/s1.jsonl"
failures=0
hook() { HOME="$H" /bin/bash "$CLI" "$@"; }
is() { if [ "$2" = "$3" ]; then echo "  ok    $1"; else failures=$((failures + 1)); printf '  FAIL  %s\n        want %s\n        got  %s\n' "$1" "$3" "$2"; fi; }
last() { tail -1 "$F" 2>/dev/null; }
lines() { [ -f "$F" ] && wc -l < "$F" | tr -d ' ' || echo gone; }
# post <tool> <tool_input json> <tool_response json> [event]
post() { printf '{"session_id":"s1","cwd":"/x/isle/work","hook_event_name":"%s","tool_name":"%s","tool_input":%s,"tool_response":%s,"tool_use_id":"t"}' "${4:-PostToolUse}" "$1" "$2" "$3" | hook set-state working; }
event() { printf '{"session_id":"s1","hook_event_name":"%s","prompt":"%s","source":"%s"}' "$1" "${2:-}" "${3:-}" | hook "${4:-set-state}" ${5:-}; }

echo "the helper"
post Edit '{"file_path":"/x/isle/work/a.txt","old_string":"two","new_string":"TWO + \"x\"","replace_all":false}' '{"filePath":"/x/isle/work/a.txt","oldString":"two","newString":"TWO + \"x\"","originalFile":"one\ntwo\nthree\n","structuredPatch":[{"oldStart":1,"oldLines":3,"newStart":1,"newLines":3,"lines":[" one","-two","+TWO + \"x\""," three"]}],"userModified":false,"replaceAll":false}'
is "an edit: a line out, a line in" "$(last)" '{"path":"/x/isle/work/a.txt","add":1,"del":1,"new":false}'
post Edit '{"file_path":"/x/isle/work/a.txt","old_string":"five","new_string":"five\n-six"}' '{"structuredPatch":[{"lines":[" four \"q\""," five","+-six"]}]}'
is "a new line that starts with a dash is still one added" "$(last)" '{"path":"/x/isle/work/a.txt","add":1,"del":0,"new":false}'
post Write '{"file_path":"/x/isle/work/sub/b.txt","content":"hello\nworld"}' '{"type":"create","content":"hello\nworld","structuredPatch":[],"originalFile":null}'
is "a new file: each of its lines" "$(last)" '{"path":"/x/isle/work/sub/b.txt","add":2,"del":0,"new":true}'
post Edit '{"file_path":"/x/isle/work/é \"q\".md","old_string":"a","new_string":"b"}' '{"originalFile":"\"structuredPatch\":[] \"type\":\"create\"","structuredPatch":[{"lines":[" x\"]","-a \"lines\":[\"+no\"]","+b","+c\\"]},{"lines":["-d","\\ No newline at end of file"]}]}'
is "text that looks like the patch isn't counted, and an odd path is kept" "$(last)" '{"path":"/x/isle/work/é \"q\".md","add":2,"del":2,"new":false}'
post NotebookEdit '{"notebook_path":"/x/isle/work/nb.ipynb","new_source":"x"}' '{"new_source":"x"}'
is "a notebook has no patch: no count" "$(last)" '{"path":"/x/isle/work/nb.ipynb","add":null,"del":null,"new":false}'
cp "$F" "$OUT/five"
post Write '{"file_path":"/x/c","content":"a\nb\n"}' '{"type":"create","content":"a\nb\n","structuredPatch":[]}'
is "a last newline starts no line" "$(last)" '{"path":"/x/c","add":2,"del":0,"new":true}'
post Write '{"file_path":"/x/c","content":"a\\n"}' '{"type":"create","content":"a\\n","structuredPatch":[]}'
is "a backslash and an n is no newline" "$(last)" '{"path":"/x/c","add":1,"del":0,"new":true}'
post Write '{"file_path":"/x/c","content":""}' '{"type":"create","content":"","structuredPatch":[]}'
is "an empty file: none" "$(last)" '{"path":"/x/c","add":0,"del":0,"new":true}'
n="$(lines)"
post Edit '{"file_path":"/x/d"}' '{}' PreToolUse
post Edit '{"file_path":"/x/d"}' '{}' PostToolUseFailure
post Read '{"file_path":"/x/d"}' '{}'
post Bash '{"command":"sed -i s/a/b/ d"}' '{}'
is "an edit about to run, one that failed, a read, a command: none noted" "$(lines)" "$n"
event Stop "" "" set-state done
is "the turn's end keeps them" "$(lines)" "$n"
event UserPromptSubmit "<task-notification> done" "" set-state working
event SessionStart "" compact set-state idle
is "so do a background task's end and a compaction" "$(lines)" "$n"
event UserPromptSubmit "next" "" set-state working
is "your next prompt clears them" "$(lines)" gone
post Edit '{"file_path":"/x/d"}' '{}'; event SessionStart "" startup set-state idle
is "a new process clears them" "$(lines)" gone
post Edit '{"file_path":"/x/d"}' '{}'; event SessionEnd "" "" end
is "the session's end clears them" "$(lines)" gone

mkdir -p "$H/.isle/changed" "$H/.isle/sessions"
cp "$OUT/five" "$F"; cp "$OUT/five" "$H/.isle/changed/busy.jsonl"
event Stop "" "" set-state done
printf '{"session_id":"busy","hook_event_name":"PreToolUse","tool_name":"Bash"}' | hook set-state working

export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
cp "$ROOT/scripts/review-changes-tests.swift" "$OUT/main.swift"
find "$ROOT/Isle" -name '*.swift' ! -name 'IsleApp.swift' -print0 | xargs -0 xcrun swiftc -swift-version 5 -Onone -D DEBUG \
  -parse-as-library -target arm64-apple-macos14.0 -module-name Isle -suppress-warnings "$OUT/main.swift" -o "$OUT/run" || exit 1
"$OUT/run" "$H/.isle" "$@" || failures=$((failures + 1))
echo "helper: $failures failed"
exit $((failures > 0))
