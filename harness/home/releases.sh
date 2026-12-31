#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/following-metadata.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
xcrun clang -fobjc-arc -Wall -Werror -I"$SRC" "$HERE/releases.m" "$SRC/Shared/ArtistProfile/SGArtistAIBadge.m" \
    "$SRC/Shared/SpotifyMetadata/SGSpotifyReleases.m" "$SRC/Shared/AdBlock/Protobuf.m" -framework Foundation -o "$OUT/releases"
"$OUT/releases"
xcrun clang -fobjc-arc -Wall -Werror -I"$SRC" "$HERE/release-scan.m" \
    "$SRC/Shared/SpotifyMetadata/SGReleaseScan.m" "$SRC/Shared/SpotifyMetadata/SGSpotifyReleases.m" \
    "$SRC/Shared/Haptics/SGHapticTrack.m" "$SRC/Shared/AdBlock/Protobuf.m" -framework Foundation -o "$OUT/release-scan"
"$OUT/release-scan"
