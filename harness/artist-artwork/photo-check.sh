#!/bin/sh
# The artist page's picture-aware photo (Redesigned/Kit/SGRCoverRead.h's SGRPhotoRead, Redesigned/Artist/ArtistHeader.x)
# as Mac Catalyst programs; no simulator. photo-read-check reads the photos of photo-fixtures.h; photo-hero-check shows
# them in the artist's hero on a page with its field, with the setting on and off, a photo swapped mid read and Apple
# Music's photo replaced by Spotify's mid read; the hero above its dissolve has to be the same bytes on and off, only
# the page's colour may differ.
# With SHOTS set to a folder, each of the four photos is drawn on the page with the setting off and on into it.
# With BASELINE set to a Git revision, the off page of that revision's sources is drawn too and must be the same bytes.
# Needs Theos ($THEOS, else ~/theos). Builds into a temporary folder (or OUT, kept).
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
LOGOS=${THEOS:-$HOME/theos}/bin/logos.pl
if [ -n "${OUT:-}" ]; then mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd); else OUT=$(mktemp -d /tmp/retrine-photo-check.XXXXXX); trap 'rm -rf "$OUT"' EXIT; fi
SDK=$(xcrun --sdk macosx --show-sdk-path)
CC="xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -g -O0 -isysroot $SDK -iframework $SDK/System/iOSSupport/System/Library/Frameworks -Wno-deprecated-declarations -Wno-objc-property-implementation -Wno-incomplete-implementation -Wno-protocol"
FRAMEWORKS="-framework UIKit -framework QuartzCore -framework CoreGraphics -framework CoreImage -framework Foundation -framework Vision"
PHOTOS="faceAtBottom largeFace noFace dark"

# read_check <SGRCoverRead.m> <out dir>: photo-read-check built with that copy of the read.
read_check() {
    READ_APP="$2/PhotoRead.app"
    mkdir -p "$READ_APP/Contents/MacOS"
    cat > "$2/PhotoRead.app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>photo-read-check</string>
<key>CFBundleIdentifier</key><string>app.retrine.harness.artist-photo-read</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
    $CC -DSGR_COVER_READ_TEST -I"$SRC" -I"$SRC/Redesigned/Kit" "$HERE/photo-read-check.m" "$1" "$SRC/Redesigned/Kit/SGRTokens.m" \
        "$SRC/Core/SGLog.m" "$SRC/Core/SGPrefs.m" $FRAMEWORKS -o "$2/PhotoRead.app/Contents/MacOS/photo-read-check"
    codesign -f -s - "$2/PhotoRead.app"
}

# hero <sources> <out dir>: the hero and the field generated from <sources> with photo-hero-check.m for main.
hero() {
    src=$1
    dir=$2
    HERO_APP="$dir/PhotoHero.app"
    mkdir -p "$dir/gen" "$dir/PhotoHero.app/Contents/MacOS"
    cat > "$dir/PhotoHero.app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>photo-hero-check</string>
<key>CFBundleIdentifier</key><string>app.retrine.harness.artist-photo-hero</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSRequiresIPhoneOS</key><true/>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
</dict></plist>
PLIST
    for f in Redesigned/Artist/ArtistHeader.x Redesigned/Artist/ArtistField.x; do
        "$LOGOS" -c generator=internal "$src/$f" > "$dir/gen/$(basename "$f" .x).m"
    done
    # An earlier revision may have no picture read.
    cover=""
    clip=""
    if [ -f "$src/Redesigned/Kit/SGRHeaderClip.m" ]; then clip="$src/Redesigned/Kit/SGRHeaderClip.m"; fi
    sideways=""
    if [ -f "$src/Redesigned/Kit/SGRSideways.m" ]; then sideways="$src/Redesigned/Kit/SGRSideways.m"; fi
    if [ -f "$src/Redesigned/Kit/SGRCoverRead.m" ]; then cover="$src/Redesigned/Kit/SGRCoverRead.m"; fi
    look=""
    if [ -f "$src/Shared/ArtistProfile/SGArtistAIBadge.m" ]; then look="$src/Shared/ArtistProfile/SGArtistAIBadge.m"; fi
    if [ -f "$src/Shared/ImageFraming/SGImageFraming.m" ]; then look="$look $src/Shared/ImageFraming/SGImageFraming.m"; fi
    for f in ArtistPhotoShape ArtistStatusInk ArtistLogoEffect ArtistLogoEffectHost; do
        if [ -f "$src/Redesigned/Artist/$f.m" ]; then look="$look $src/Redesigned/Artist/$f.m"; fi
    done
    $CC -DSGR_COVER_READ_TEST -I"$src" -I"$src/Redesigned/Artist" "$HERE/../catalyst-start.c" "$HERE/photo-hero-check.m" "$HERE/photo-stubs.m" "$dir"/gen/*.m $cover $look \
        "$src"/Redesigned/Artist/ArtistArtwork.m $clip "$src"/Core/SGLog.m "$src"/Core/SGPrefs.m \
        "$src"/Redesigned/Kit/SGRTokens.m "$src"/Redesigned/Kit/SGRPalette.m "$src"/Redesigned/Kit/SGRField.m "$src"/Redesigned/Kit/SGRFlow.m \
        "$src/Shared/TrackColors/TrackInk.m" \
        "$src"/Redesigned/Kit/SGRFluid.m "$src"/Redesigned/Kit/SGRFluidGPU.m "$src"/Redesigned/Kit/SGRHeroVeil.m "$src"/Redesigned/Kit/SGRStretchHero.m \
        $sideways \
        "$src"/Shared/AnimatedArtwork/SGMotionClip.m "$src"/Shared/AdBlock/Protobuf.m \
        $FRAMEWORKS -framework Metal -framework CoreMotion -framework AVFoundation -framework CoreMedia -framework CoreVideo \
        -o "$dir/PhotoHero.app/Contents/MacOS/photo-hero-check"
    sh "$HERE/../catalyst-scene.sh" "$dir/PhotoHero.app" StatusScene
    codesign -f -s - "$dir/PhotoHero.app"
}

ON="-spotifyglass.redesign.artist.adaptivePhoto YES"

read_check "$SRC/Redesigned/Kit/SGRCoverRead.m" "$OUT/read"
"$READ_APP/Contents/MacOS/photo-read-check"

hero "$SRC" "$OUT/hero"
check() {
    sh "$HERE/../launch-catalyst.sh" "$HERO_APP" "PASS artist photo $1" --args "$@"
}
mkdir -p "$OUT/shots"
for photo in $PHOTOS; do
    check on "$photo" "$OUT/shots" $ON
    check off "$photo" "$OUT/shots"
    if ! cmp -s "$OUT/shots/$photo-on-photo.png" "$OUT/shots/$photo-off-photo.png"; then
        echo "[harness] FAIL $photo: the hero above its dissolve is drawn differently with the setting on"
        exit 1
    fi
    echo "[harness] PASS $photo: the hero above its dissolve is the same bytes on and off"
    if [ -n "${SHOTS:-}" ]; then cp "$OUT/shots/$photo-on.png" "$OUT/shots/$photo-off.png" "$SHOTS/"; fi
done
check swap $ON
check source $ON -spotifyglass.redesign.artist.applePhoto YES
check motion -spotifyglass.redesign.artist.applePhoto NO -spotifyglass.redesign.artist.adaptivePhoto NO
check layout
check styles "$OUT/shots"
check status
if [ -n "${SHOTS:-}" ]; then cp "$OUT"/shots/style-*.png "$SHOTS/"; fi

if [ -n "${BASELINE:-}" ]; then
    git -C "$HERE/../.." archive --prefix=baseline/ "$BASELINE" tweak/Sources | tar -x -C "$OUT"
    hero "$OUT/baseline/tweak/Sources" "$OUT/baseline/hero"
    mkdir -p "$OUT/baseline/shots"
    check off noFace "$OUT/baseline/shots"
    if ! cmp -s "$OUT/shots/noFace-off.png" "$OUT/baseline/shots/noFace-off.png"; then
        echo "[harness] FAIL the artist page with the setting off is not drawn as at $BASELINE"
        exit 1
    fi
    echo "[harness] PASS setting off: the artist page is drawn byte for byte as at $BASELINE"
fi
