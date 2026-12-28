#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-web-remote.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
xcrun --sdk macosx clang -fobjc-arc -Wall -Werror -I"$SRC" -DSG_REMOTE_LOOPBACK=1 \
    "$HERE/check.m" "$SRC/Shared/WebRemote/SGRemoteServer.m" "$SRC/Shared/WebRemote/SGRemoteHTTP.m" \
    "$SRC/Shared/WebRemote/SGRemotePlayback.m" -framework Foundation -framework Security -o "$OUT/retrine-web-remote"
python3 -B "$HERE/check.py" "$OUT/retrine-web-remote" "$SRC/../layout/Library/Application Support/Retrine.bundle/WebRemote"
