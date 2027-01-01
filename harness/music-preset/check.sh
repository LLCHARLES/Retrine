#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-preset.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
APP="$OUT/Preset.app"
mkdir -p "$APP/Contents/MacOS"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Preset</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>app.retrine.test.music-preset</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
sh "$HERE/sources.sh" "$SRC" > "$OUT/preset-inputs.m"
sed '/^static NSDictionary \*storedDefaults/,$d' "$SRC/App/About/Backup.m" > "$OUT/settings-filter.inc"
sed -n '/^BOOL SGRedesignedUIStored(void)/,/^}/p' "$SRC/Core/SGUIMode.m" >> "$OUT/settings-filter.inc"
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" -fobjc-arc -Wl,-dead_strip \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -I"$OUT" -I"$SRC/App/About" -I"$SRC/Redesigned/Lyrics" \
    "$HERE/check.m" "$HERE/refresh.m" "$OUT/preset-inputs.m" "$SRC/App/MusicPreset.m" \
    "$SRC/Redesigned/Kit/SGRRefinements.m" "$SRC/Core/SGPrefs.m" \
    -framework Foundation -framework UIKit -framework CoreGraphics -framework QuartzCore \
    -o "$APP/Contents/MacOS/Preset"
CFFIXED_USER_HOME="$OUT" "$APP/Contents/MacOS/Preset"
