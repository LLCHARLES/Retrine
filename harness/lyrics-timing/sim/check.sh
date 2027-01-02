#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/lyrics-timing-ui.XXXXXX")
device=
trap 'if [ -n "$device" ]; then python3 "$HERE/../../sim-pool.py" release "$device"; fi; rm -rf "$WORK"' EXIT
OUT="$WORK" sh "$HERE/build.sh"
runtime=$(xcrun simctl list runtimes available | sed -n 's/.* - \(com.apple.CoreSimulator.SimRuntime.iOS-[0-9-]*\)$/\1/p' | tail -1)
device=$(python3 "$HERE/../../sim-pool.py" create "LyricsTiming-$$" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro "$runtime")
xcrun simctl install "$device" "$WORK/LyricsTiming.app"
xcrun simctl launch --terminate-running-process --console-pty "$device" app.retrine.harness.lyricstiming > "$WORK/run.log" 2>&1 || { cat "$WORK/run.log"; exit 1; }
grep -F 'PASS AI lyrics timing cards' "$WORK/run.log" || { cat "$WORK/run.log"; exit 1; }
