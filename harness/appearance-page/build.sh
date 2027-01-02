#!/bin/sh
# Builds the Appearance page harness for the simulator: either look's appearance rows, the font rows and their
# import, the Settings/ framework as they are in the tweak, stubs.m for what the hooks hold.
set -e
SRC=$(cd "$(dirname "$0")/../../tweak/Sources" && pwd)
OUT=${OUT:-$(dirname "$0")/build}
rm -rf "$OUT"; mkdir -p "$OUT/AppearancePageHarness.app"

SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
sh "$(dirname "$0")/../prefs/mode-source.sh" "$SRC" > "$OUT/SGUIMode.m"
for source in Kit/SGRPlainBar Pages/ModPageBar Pages/PageAppearance Pages/BrowseViewport Pages/ChatComposerGlass Kit/SGRSheetPopups Profile/ProfilePlaylists Playlist/PlaylistAddSongs Playlist/PlaylistFindList Playlist/PlaylistBar Search/SearchHeader; do
    "${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/$source.x" > "$OUT/${source##*/}.m"
done
xcrun -sdk iphonesimulator clang -target $(uname -m)-apple-ios17.0-simulator -fobjc-arc -g -O0 \
    -I"$SRC" -I"$SRC/Redesigned/Pages" -I"$SRC/Redesigned/Kit" -I"$SRC/Redesigned/Playlist" -I"$OUT" -isysroot "$SDK" -Wall -Werror -Wno-deprecated-declarations -Wl,-dead_strip \
    "$OUT/SGRPlainBar.m" "$OUT/ModPageBar.m" "$OUT/PageAppearance.m" "$OUT/BrowseViewport.m" "$OUT/ChatComposerGlass.m" "$SRC/Redesigned/Pages/PageBar.m" "$SRC/Redesigned/Kit/SGRPass.m" "$SRC/Redesigned/Kit/SGRSurface.m" \
    "$(dirname "$0")/main.m" "$(dirname "$0")/secondary.m" "$(dirname "$0")/../scene.m" "$(dirname "$0")/../fonts/import-io.m" "$(dirname "$0")/stubs.m" \
    "$SRC"/Native/Appearance/AppearanceSettings.m "$SRC"/Redesigned/Kit/SGRAppearanceSettings.m "$SRC/Redesigned/Kit/SGRAccentSwatches.m" "$SRC"/Shared/Fonts/FontImport.m \
    "$SRC/App/SGFontPreview.m" "$SRC/Shared/TrackColors/TrackColors.m" "$SRC/Shared/TrackColors/TrackColorSettings.m" \
    "$SRC/App/Appearance/Studio.m" "$SRC/Shared/AppIcon/AppIcon.m" "$SRC/Core/SGAccentWash.m" \
    "$SRC"/Native/Appearance/AccentHistory.m "$SRC"/Native/Appearance/AccentSheet.m \
    "$SRC"/Redesigned/Kit/SGRAccentHistory.m "$SRC"/Redesigned/Kit/SGRAccentSheet.m \
    "$SRC"/Shared/ContextMenu/MenuLayout.m "$SRC"/Shared/ContextMenu/MenuSettings.m "$SRC"/Shared/ContextMenu/MenuSection.m \
    "$SRC"/Redesigned/Kit/SGRGlass.m "$SRC"/Redesigned/Kit/SGRChips.m "$OUT/PlaylistAddSongs.m" "$OUT/PlaylistFindList.m" "$OUT/PlaylistBar.m" "$OUT/SearchHeader.m" "$SRC"/Redesigned/Kit/SGRRestyle.m "$SRC"/Redesigned/Kit/SGRRefinements.m \
    "$SRC"/Shared/Fonts/FontLibrary.m "$SRC"/Shared/Fonts/FontLibraryPage.m "$SRC"/Shared/Fonts/FontSelection.m "$SRC"/Core/SGFileHash.m \
    "$SRC"/Settings/SGPage.m "$SRC/Settings/SGRestartBar.m" "$SRC"/Settings/SGPageStyle.m "$SRC"/Settings/SGModPage.m "$SRC/Settings/SGPictureCell.m" "$SRC/Redesigned/Kit/SGRMiniatures.m" "$SRC"/Settings/SGSettingsSearch.m "$SRC"/Settings/SGSettingsIndex.m "$SRC"/Settings/SGGlowSwitch.m \
    "$SRC"/Core/SGLog.m "$SRC"/Core/SGPrefs.m "$SRC"/Core/SGLocalize.m "$SRC"/Core/SGGlass.m "$SRC"/Core/SGBackdropLuma.m "$SRC"/Core/SGViewTree.m "$SRC"/Core/SGFlagForce.m -iquote "$SRC/Core" "$OUT/SGUIMode.m" \
    "$(dirname "$0")/../glass-choices/legacy-renderer.m" "$SRC/Core/SGGlassTouch.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation -framework CoreText -framework UniformTypeIdentifiers \
    "$SRC/Core/SGDataRoot.m" -o "$OUT/AppearancePageHarness.app/AppearancePageHarness"

cat > "$OUT/AppearancePageHarness.app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AppearancePageHarness</string>
<key>CFBundleIdentifier</key><string>com.vojta.appearancepageharness</string>
<key>CFBundleName</key><string>AppearancePageHarness</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UIUserInterfaceStyle</key><string>Dark</string>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
<key>UISupportedInterfaceOrientations~ipad</key><array>
    <string>UIInterfaceOrientationPortrait</string><string>UIInterfaceOrientationPortraitUpsideDown</string>
    <string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string>
</array>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
  <key>UIApplicationSupportsMultipleScenes</key><false/>
  <key>UISceneConfigurations</key><dict>
    <key>UIWindowSceneSessionRoleApplication</key><array><dict>
      <key>UISceneConfigurationName</key><string>Default</string>
      <key>UISceneDelegateClassName</key><string>SGRHarnessScene</string>
    </dict></array>
  </dict>
</dict>
</dict></plist>
PLIST
PYTHONPATH="$SRC/../../scripts" python3 -B - "$OUT/AppearancePageHarness.app" <<'PY'
import sys
from pathlib import Path
import icon_pack

icons = {name: icon_pack.ROOT / (key + ".png") for key, name in icon_pack.GALLERY_IDS.items()
         if key.startswith("Retrine")}
icons["Spotify_Light"] = icon_pack.ROOT / "Spotify_Light.png"
icon_pack.install(Path(sys.argv[1]), icons, replace=True, home="Retrine")
PY
echo "built $OUT/AppearancePageHarness.app"
