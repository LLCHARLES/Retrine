#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=${OUT:-$HERE/build}
mkdir -p "$OUT"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -Wall \
    -I"$HERE/../sing/download/shim" -I"$SRC" "$HERE/main.m" \
    "$SRC/Shared/LyricsTiming/SGTimingAudio.m" "$SRC/Shared/LyricsTiming/SGTimingEngine.m" \
    "$SRC/Shared/LyricsTiming/SGTimingAlignment.m" "$SRC/Shared/LyricsTiming/SGTimingCache.m" \
    "$SRC/Shared/Lyrics/KaraokeTiming.m" "$SRC/Shared/AdBlock/Protobuf.m" "$SRC/Shared/ModelDownload/SGModelStore.m" \
    "$SRC/Core/SGLocalize.m" "$SRC/Core/SGDataRoot.m" "$SRC/Core/SGFileHash.m" "$SRC/Core/SGFolderLimit.m" \
    -framework Foundation -framework UIKit -framework CoreML -framework Network -framework AudioToolbox \
    -framework Accelerate -framework NaturalLanguage -o "$OUT/timing"
