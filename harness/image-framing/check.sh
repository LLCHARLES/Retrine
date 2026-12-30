#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-image-framing.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
APP="$OUT/ImageFraming.app"
mkdir -p "$APP/Contents/MacOS" "$OUT/home"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.retrine.image-framing.check</string>
<key>CFBundleExecutable</key><string>image-framing-check</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
sh "$HERE/../catalyst-scene.sh" "$APP" FramingScene
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -I"$SRC" \
    "$HERE/../catalyst-start.c" "$HERE/check.m" \
    "$SRC/Shared/ImageFraming/SGImageFraming.m" "$SRC/Shared/ImageFraming/SGImageFramingEditor.m" \
    "$SRC/Shared/ImageFraming/SGAlbumFraming.m" \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics \
    -o "$APP/Contents/MacOS/image-framing-check"
codesign -f -s - "$APP"
CFFIXED_USER_HOME="$OUT/home" sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS framing: geometry, pixels, validation, persistence and editor'
