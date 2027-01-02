#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../../tweak/Sources" && pwd)
OUT=${OUT:-$HERE/build}
APP=$OUT/LyricsTiming.app
mkdir -p "$APP"
sed '/^#pragma mark - Search LRCLIB/,$d' "$SRC/Redesigned/Lyrics/LyricsTools.m" > "$OUT/sheet.inc"
sed '/^SGModSection \*SGLyricsTimingSection/,$d' "$SRC/Shared/LyricsTiming/SGLyricsTimingSettings.m" > "$OUT/picker.inc"
sed -n '/^@implementation SGModRow /,/^@end/p; /^SGModRow \*SGSwitchRow(/,/^}/p; /^SGModRow \*SGOptionRow(/,/^}/p' \
    "$SRC/Settings/SGModPageRows.inc" >> "$OUT/picker.inc"
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun -sdk iphonesimulator clang -target "$(uname -m)-apple-ios17.0-simulator" -isysroot "$SDK" -Wall -fobjc-arc \
    -I"$SRC" -I"$OUT" -I"$SRC/Redesigned/Lyrics" -I"$SRC/Shared/LyricsTiming" \
    "$HERE/main.m" "$SRC/Shared/ModelDownload/SGModelPicker.m" "$HERE/../../scene.m" \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics -o "$APP/LyricsTiming"
cat > "$APP/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.retrine.harness.lyricstiming</string>
<key>CFBundleExecutable</key><string>LyricsTiming</string>
<key>CFBundleName</key><string>LyricsTiming</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
<key>UIApplicationSupportsMultipleScenes</key><false/>
<key>UISceneConfigurations</key><dict><key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneConfigurationName</key><string>Default</string>
<key>UISceneDelegateClassName</key><string>SGRHarnessScene</string>
</dict></array></dict></dict>
</dict></plist>
PLIST
