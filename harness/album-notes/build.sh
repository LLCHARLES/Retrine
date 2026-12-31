#!/bin/bash
set -e
cd "$(dirname "$0")"
OUT=$(mktemp -d /tmp/retrine-album-notes.XXXXXX)
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
SRC=../../tweak/Sources
xcrun swiftc -target "$(uname -m)-apple-ios17.0-macabi" -sdk "$SDK" -Fsystem "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -parse-as-library -emit-object -wmo "$SRC/Redesigned/Album/AlbumFooterPlugin.swift" FooterFixture.swift -o "$OUT/Footer.o"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal ../../tweak/Sources/Redesigned/Album/AlbumSections.x > "$OUT/AlbumSections.m"
xcrun -sdk macosx clang -target $(uname -m)-apple-ios17.0-macabi -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -fobjc-arc -DSG_MOTION_TEST_STORE -DSG_ALBUM_NOTES_TEST_PROBE -I ../../tweak/Sources -I ../../tweak/Sources/Redesigned/Album \
    -framework UIKit -framework Foundation -framework CoreGraphics -framework AVFoundation -framework CoreMedia -framework CoreVideo \
    -L"$(dirname "$(xcrun --find swiftc)")/../lib/swift/maccatalyst" -L"$SDK/usr/lib/swift" -framework QuartzCore "$OUT/Footer.o" \
    "$SRC/Redesigned/Album/AlbumRadio.m" "$SRC/Redesigned/Album/AlbumRanking.m" "$SRC/Redesigned/Album/AlbumRecommendations.m" \
    "$SRC/Shared/ListeningStats/SGPlayLog.m" "$SRC/Shared/ListeningStats/SGTopCharts.m" "$SRC/Shared/VitrineDJ/SGDJSets.m" \
    "$SRC/Shared/SpotifyMetadata/SGSpotifyReleases.m" "$SRC/Redesigned/Artist/ReleaseCard.m" \
    main.m catalog-boundary.m "$OUT/AlbumSections.m" ../../tweak/Sources/Core/SGLog.m ../../tweak/Sources/Shared/AnimatedArtwork/SGMotionCatalog.m \
    ../../tweak/Sources/Core/SGFolderLimit.m ../../tweak/Sources/Shared/AnimatedArtwork/SGCatalogStore.m \
    ../../tweak/Sources/Shared/Lyrics/LyricsLanguage.m -framework NaturalLanguage -Wl,-dead_strip \
    ../../tweak/Sources/Redesigned/Album/AlbumSpotifyCounts.m ../../tweak/Sources/Shared/AdBlock/Protobuf.m \
    ../../tweak/Sources/Shared/SpotifyMetadata/SGSpotifyCounts.m \
    ../../tweak/Sources/Shared/AnimatedArtwork/SGMotionTicket.m ../../tweak/Sources/Redesigned/Album/AlbumNotes.m -o "$OUT/retrine-album-notes-check"
RETRINE_TEST_ROOT="$OUT/catalog" "$OUT/retrine-album-notes-check" fixtures/catalog.json
