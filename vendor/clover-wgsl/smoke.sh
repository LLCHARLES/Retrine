#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$here/build"
SDKROOT=$(xcrun --sdk macosx --show-sdk-path)
export SDKROOT
cc=(xcrun --sdk macosx clang -arch "$(uname -m)")
python3 -B "$here/build.py" smoke "${cc[@]}" -Iinclude tests/smoke.c -o build/smoke
cd "$here"
build/smoke tests/smoke.wgsl build/smoke.metal
"${cc[@]}" -fobjc-arc -framework Foundation -framework Metal tests/compile.m -o build/compile
build/compile build/smoke.metal
