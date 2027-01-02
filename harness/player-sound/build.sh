#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
FX="$SRC/Shared/AudioEffects"
OUT=$1
APP="$OUT/PlayerSound.app"
mkdir -p "$APP"
sed -n '/^float SGPlayerReverb(void) {/,/^static float snappedSpeed/{ /^static float snappedSpeed/!p; }' \
    "$SRC/Shared/Player/SpeedPitchMenu.x" > "$OUT/Reverb.inc"
xcrun --sdk iphonesimulator clang -target "$(uname -m)-apple-ios17.0-simulator" -fobjc-arc -O0 -Wall \
    -isysroot "$(xcrun --sdk iphonesimulator --show-sdk-path)" -I"$SRC" -I"$FX" -I"$OUT" \
    "$HERE/check.m" "$HERE/../scene.m" "$HERE/../audio-effects-page/stubs.m" \
    "$SRC/Redesigned/Player/PlayerSound.m" "$SRC/Redesigned/Player/PlayerChorus.m" \
    "$SRC/Shared/Player/SpeedPitchSongs.m" "$SRC/Shared/Player/SoundStyle.m" \
    "$SRC/Shared/Lyrics/KaraokeTiming.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    "$FX/AudioEffectsPresets.m" "$FX/AutoEq.m" "$FX/AudioEffectsFiles.m" "$FX/AudioEffectsSettings.m" \
    "$FX/SGDSPCurveView.m" "$FX/SGDSPFilters.m" "$SRC/Core/SGDataRoot.m" "$SRC/Core/SGLog.m" \
    -framework UIKit -framework CoreGraphics -framework QuartzCore -framework Foundation -framework Accelerate \
    -framework AudioToolbox -Wl,-dead_strip -o "$APP/PlayerSound"
cat > "$APP/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>PlayerSound</string>
<key>CFBundleIdentifier</key><string>com.retrine.player-sound-check</string>
<key>CFBundleName</key><string>PlayerSound</string>
<key>CFBundleVersion</key><string>1</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneDelegateClassName</key><string>SGRHarnessScene</string>
</dict></array></dict></dict></dict></plist>
PLIST
