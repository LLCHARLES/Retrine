#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/home-mymix-sim.XXXXXX")
UDID=
cleanup() {
    rm -rf "$WORK"
    if [ -n "$UDID" ]; then python3 -B "$HERE/../sim-pool.py" release "$UDID"; fi
}
trap cleanup EXIT
APP="$WORK/HomeMix.app"
mkdir "$APP"
sed -n '/^#pragma mark - visibility through the ancestor chain/,/^#pragma mark - views/p' \
    "$SRC/Redesigned/Kit/SGRRestyle.m" > "$WORK/visibility.inc"
xcrun --sdk iphonesimulator clang -target "$(uname -m)-apple-ios17.0-simulator" -fobjc-arc -Wall \
    -isysroot "$(xcrun --sdk iphonesimulator --show-sdk-path)" -I"$SRC" -I"$WORK" \
    "$HERE/sim-check.m" "$HERE/../scene.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGLocalize.m" \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics -o "$APP/HomeMix"
cat > "$APP/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>HomeMix</string>
<key>CFBundleIdentifier</key><string>com.retrine.home-mymix-check</string>
<key>CFBundleName</key><string>HomeMix</string>
<key>CFBundleVersion</key><string>1</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneDelegateClassName</key><string>SGRHarnessScene</string>
</dict></array></dict></dict></dict></plist>
PLIST
UDID=$(python3 -B "$HERE/../sim-pool.py" create "HomeMix-$$")
xcrun simctl install "$UDID" "$APP"
python3 -B "$HERE/../sim-launch.py" "$UDID" com.retrine.home-mymix-check -AppleLanguages '(en)' -AppleLocale en_US
