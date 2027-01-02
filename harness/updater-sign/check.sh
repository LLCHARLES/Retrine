#!/bin/bash
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SIGNER="$HERE/../../tweak/Sources/App/About/Updater/Signer"
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-sign.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
export TMPDIR="$OUT/"
SSL=$(brew --prefix openssl@3)
xcrun clang -fobjc-arc -Wall -Wextra -Werror -I"$SSL/include" -L"$SSL/lib" -lcrypto \
    -I"$SIGNER" "$HERE/check.m" "$SIGNER/SGZSign.m" "$SIGNER/../SGUpdaterArchiveImage.m" \
    -framework Foundation -framework Security -o "$OUT/updater-sign"
APP="$OUT/RetrineUpdater/$(uuidgen)/Payload/Spotify.app"
EXT="$APP/PlugIns/WidgetExtension.appex"
FIXED="$OUT/RetrineUpdater/$(uuidgen)/Payload/Spotify.app"
RESTRICTED="$OUT/RetrineUpdater/$(uuidgen)/Payload/Spotify.app"
PLAIN="$OUT/RetrineUpdater/$(uuidgen)/Payload/Spotify.app"
ACTION="$PLAIN/PlugIns/OpenInRetrine.appex"
FRAMEWORK="$APP/Frameworks/Library.framework"
LIB="$APP/Frameworks/Helper.dylib"
mkdir -p "$EXT" "$ACTION" "$FRAMEWORK/_CodeSignature" "$(dirname "$FIXED")" "$(dirname "$RESTRICTED")"
echo stale > "$FRAMEWORK/_CodeSignature/CodeResources"
printf 'int main(void) {return 0;}\n' | xcrun --sdk iphoneos clang -target arm64-apple-ios16.0 \
    -Wl,-no_adhoc_codesign -x c - -o "$APP/Spotify"
SHIM="$APP/Frameworks/SpotifyGlassAppGroups.dylib"
printf 'int group(void) {return 0;}\n' | xcrun --sdk iphoneos clang -target arm64-apple-ios16.0 \
    -dynamiclib -install_name '@rpath/SpotifyGlassAppGroups.dylib' -Wl,-no_adhoc_codesign -x c - -o "$SHIM"
printf 'extern int group(void); int main(void) {return group();}\n' | xcrun --sdk iphoneos clang \
    -target arm64-apple-ios16.0 -Wl,-no_adhoc_codesign "$SHIM" -x c - -o "$EXT/WidgetExtension"
for name in IntentsExtension NotificationServiceExtension NotificationContentExtension LocalFilesShareExtension OpenInRetrine; do
    mkdir "$APP/PlugIns/$name.appex"
    case "$name" in
        IntentsExtension|NotificationServiceExtension) src="$EXT/WidgetExtension" ;;
        *) src="$APP/Spotify" ;;
    esac
    cp "$src" "$APP/PlugIns/$name.appex/$name"
done
cp "$APP/Spotify" "$PLAIN/Spotify"
cp "$APP/Spotify" "$ACTION/OpenInRetrine"
printf 'int helper(void) {return 1;}\n' | xcrun --sdk iphoneos clang -target arm64-apple-ios16.0 \
    -dynamiclib -install_name '@rpath/Helper.dylib' -Wl,-no_adhoc_codesign -x c - -o "$LIB"
cp "$LIB" "$FRAMEWORK/Library"
echo content > "$FRAMEWORK/resource"
"$OUT/updater-sign" "$APP" "$PLAIN" "$FIXED" "$RESTRICTED"
for file in "$LIB" "$FRAMEWORK" "$APP"/PlugIns/*.appex "$APP" "$ACTION" "$PLAIN" "$FIXED"/PlugIns/*.appex "$FIXED"; do
    /usr/bin/codesign --verify --strict --verbose=2 "$file"
done
python3 - "$APP" "$FIXED" "$PLAIN" "$ACTION" "$RESTRICTED" <<'PY'
from pathlib import Path
import plistlib
import subprocess
import sys

def grants(bundle):
    return plistlib.loads(subprocess.check_output(["/usr/bin/codesign", "-d", "--entitlements", "-", "--xml", bundle]))

host_id = "TEST123456.app.example.music"
credentials = "TEST123456.app.example.music.com.spotify.client.extension-credentials"
for fixed, app in enumerate(map(Path, sys.argv[1:3])):
    host = grants(app)
    assert host["application-identifier"] == host_id and host["keychain-access-groups"] == [host_id, credentials]
    expected = ["group.five", "group.two", "group.three", "group.four", "group.one"] if fixed else ["group.app.example.widget"]
    assert host["com.apple.security.application-groups"] == expected
    for plugin in (app / "PlugIns").glob("*.appex"):
        ent = grants(plugin)
        shared = plugin.stem in ("WidgetExtension", "IntentsExtension", "NotificationServiceExtension")
        app_id = host_id if fixed else host_id + "." + plugin.stem
        assert ent["application-identifier"] == app_id
        assert ent.get("keychain-access-groups") == ([credentials] if shared else None if fixed else [app_id])
        assert ent.get("com.apple.security.application-groups") == (expected if shared else None)
        assert (plugin / "embedded.mobileprovision").read_bytes() == (app / "embedded.mobileprovision").read_bytes()
restricted = Path(sys.argv[5])
assert grants(restricted)["keychain-access-groups"] == [host_id]
for plugin in (restricted / "PlugIns").glob("*.appex"):
    assert "keychain-access-groups" not in grants(plugin)
plain, action = map(grants, sys.argv[3:5])
assert plain["keychain-access-groups"] == ["TEST123456.app.example.music"]
assert action["keychain-access-groups"] == ["TEST123456.app.example.music.openinretrine"]
assert "com.apple.security.application-groups" not in plain and "com.apple.security.application-groups" not in action
PY
echo tampered >> "$FRAMEWORK/resource"
if /usr/bin/codesign --verify --strict "$APP" 2>/dev/null; then
    echo 'nested resource tampering was not detected' >&2
    exit 1
fi
