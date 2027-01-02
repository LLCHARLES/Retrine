#!/bin/sh
# Mac Catalyst host harness for Native Queue History (QueueHistory.x + SGNativeQueueHistory*.m + SGQueueHistory.m).
set -eu
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(CDPATH='' cd -- "$HERE/../../tweak/Sources" && pwd)}
LOGOS=${THEOS:-$HOME/theos}/bin/logos.pl
if [ ! -x "$LOGOS" ] && [ ! -f "$LOGOS" ]; then
    echo "error: logos.pl not found at $LOGOS (set THEOS)" >&2
    exit 1
fi
OUT=$(mktemp -d "${TMPDIR:-/tmp}/native-queue-history-check.XXXXXX")
trap 'rm -rf "$OUT"' EXIT INT TERM HUP
APP=$OUT/Check.app
mkdir -p "$APP/Contents/MacOS"
SDK=$(xcrun --sdk macosx --show-sdk-path)
TARGET="$(uname -m)-apple-ios17.0-macabi"
perl "$LOGOS" -c generator=internal "$SRC/Native/Player/QueueHistory.x" > "$OUT/QueueHistory.gen.m"
xcrun clang -target "$TARGET" -fobjc-arc -g -O0 -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" \
    -Werror -Wno-deprecated-declarations \
    "$HERE/../catalyst-start.c" \
    "$HERE/check.m" \
    "$OUT/QueueHistory.gen.m" \
    "$SRC/Core/SGLog.m" \
    "$SRC/Native/Player/SGNativeQueueHistory.m" \
    "$SRC/Native/Player/SGNativeQueueHistoryViews.m" \
    "$SRC/Native/Player/SGNativeQueueHistoryMedia.m" \
    "$SRC/Shared/ImageFraming/SGImageFraming.m" \
    "$SRC/Shared/Player/SGQueueHistory.m" \
    "$SRC/Shared/AdBlock/Protobuf.m" \
    "$SRC/Shared/SpotifyMetadata/SGShowCover.m" \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics -framework ImageIO \
    -o "$APP/Contents/MacOS/Check"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.native.queuehistory</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
sh "$HERE/../catalyst-scene.sh" "$APP" SGNQHarnessScene
codesign -f -s - "$APP" >/dev/null 2>&1
sh "$HERE/../launch-catalyst.sh" "$APP" 'native queue history checks: \([1-9][0-9]*\) of \1 right -- PASS'
