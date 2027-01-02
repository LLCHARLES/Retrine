#!/bin/sh
# iOS Simulator harness for the redesigned Explore / Discover experience
# (ExploreCarouselView, ExploreExperienceView, ExploreMotifLayer, ExploreModel, SearchCards.x, SGRPalette).
# Exits nonzero on failure and cleans up owned temporary build artifacts without masking release failures.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
if [ -n "${HARNESS_BUILD_DIR:-}" ]; then
    mkdir -p "$HARNESS_BUILD_DIR"
    OUT=$(mktemp -d "$HARNESS_BUILD_DIR/explore-cards-sim.XXXXXX")
else
    OUT=$(mktemp -d "${TMPDIR:-/tmp}/explore-cards-sim.XXXXXX")
fi
UDID=""
cleanup() {
    status=$?
    release_status=0
    if [ -n "$UDID" ]; then
        python3 -B "$HERE/../sim-pool.py" release "$UDID" || release_status=$?
    fi
    if [ -n "${OUT:-}" ] && [ -d "$OUT" ]; then
        rm -rf "$OUT"
    fi
    if [ "$status" -eq 0 ] && [ "$release_status" -ne 0 ]; then
        exit "$release_status"
    fi
    exit "$status"
}
trap cleanup EXIT

APP=$OUT/ExploreCardsHarness.app
mkdir -p "$OUT/gen" "$APP"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Search/SearchCards.x" > "$OUT/gen/SearchCards.m"

SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun -sdk iphonesimulator clang -target "$(uname -m)-apple-ios17.0-simulator" -fobjc-arc -g -O0 \
    -I"$SRC" -I"$SRC/Redesigned/Search" -isysroot "$SDK" -Wno-deprecated-declarations \
    "$HERE/sim-check.m" \
    "$OUT/gen/SearchCards.m" \
    "$SRC/Redesigned/Search/ExploreModel.m" \
    "$SRC/Redesigned/Search/ExploreMotifLayer.m" \
    "$SRC/Redesigned/Search/ExploreCarouselView.m" \
    "$SRC/Redesigned/Search/ExploreExperienceView.m" \
    "$SRC/Redesigned/Kit/SGRPalette.m" \
    "$SRC/Redesigned/Kit/SGRModeCover.m" \
    "$SRC/Core/SGViewTree.m" \
    "$SRC/Core/SGVisualMode.m" \
    "$SRC/Core/SGLog.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework CoreImage -framework Foundation \
    -Wl,-dead_strip \
    -o "$APP/ExploreCardsHarness"

cat > "$APP/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ExploreCardsHarness</string>
<key>CFBundleIdentifier</key><string>app.retrine.test.explore-cards-sim</string>
<key>CFBundleName</key><string>ExploreCardsHarness</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UIUserInterfaceStyle</key><string>Dark</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
  <key>UIApplicationSupportsMultipleScenes</key><false/>
</dict>
</dict></plist>
PLIST

UDID=$(python3 -B "$HERE/../sim-pool.py" create "ExploreCardsHarness-$$")
xcrun simctl install "$UDID" "$APP"
python3 -B "$HERE/../sim-launch.py" "$UDID" app.retrine.test.explore-cards-sim -AppleLanguages '(en)' -AppleLocale en_US
