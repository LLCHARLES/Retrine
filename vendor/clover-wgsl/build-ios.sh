#!/bin/bash
set -euo pipefail
export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-16.0}"
exec python3 -B "$(dirname "$0")/build.py" ios
