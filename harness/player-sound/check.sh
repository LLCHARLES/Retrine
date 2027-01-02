#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/retrine-player-sound.XXXXXX")
UDID=
cleanup() {
    if [ -n "$UDID" ]; then python3 "$HERE/../sim-pool.py" release "$UDID"; fi
    rm -rf "$WORK"
}
trap cleanup EXIT
sh "$HERE/build.sh" "$WORK"
UDID=$(python3 "$HERE/../sim-pool.py" create "PlayerSound-$$")
xcrun simctl install "$UDID" "$WORK/PlayerSound.app"
python3 -B "$HERE/../sim-launch.py" "$UDID" com.retrine.player-sound-check -AppleLanguages '(en)' -AppleLocale en_US
