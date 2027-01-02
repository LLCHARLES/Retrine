#!/bin/sh
# Host unit harness for ExploreModel (Redesigned/Search/ExploreModel.m): zero-fake-data guarantees,
# strict ISO release date parsing, relative release text formatting, pill omission, category chip
# derivation/filtering, and Moods & genres motif derivation. Exits nonzero on failure.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/explore-cards-host.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -fobjc-arc -g -O0 -isysroot "$SDK" \
    -I"$SRC" -I"$SRC/Redesigned/Search" \
    "$HERE/host-check.m" "$SRC/Redesigned/Search/ExploreModel.m" \
    -framework Foundation \
    -o "$OUT/explore-cards-host"
CFFIXED_USER_HOME="$OUT" "$OUT/explore-cards-host"
