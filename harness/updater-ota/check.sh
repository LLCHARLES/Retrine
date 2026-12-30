#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-ota.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios16.0-macabi" -fobjc-arc -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" \
    "$HERE/main.m" "$SRC/Core/SGLocalize.m" -framework UIKit -framework Security \
    -framework Foundation -framework Network -o "$OUT/ota-check"
cd "$OUT"
umask 077
printf '%s\n' 'basicConstraints=critical,CA:true' 'keyUsage=critical,keyCertSign,cRLSign' > ca.ext
printf '%s\n' 'basicConstraints=critical,CA:false' 'subjectAltName=DNS:local.retrine.app' \
    'keyUsage=critical,digitalSignature' 'extendedKeyUsage=serverAuth' > leaf.ext
for name in root intermediate leaf; do
    openssl ecparam -name prime256v1 -genkey -noout -out "$name.key"
    openssl req -new -key "$name.key" -subj "/CN=$name" -out "$name.csr"
done
openssl x509 -req -in root.csr -signkey root.key -set_serial 1 -days 90 -sha256 -extfile ca.ext -out root.pem
openssl x509 -req -in intermediate.csr -CA root.pem -CAkey root.key -set_serial 2 -days 80 -sha256 -extfile ca.ext -out intermediate.pem
openssl x509 -req -in leaf.csr -CA intermediate.pem -CAkey intermediate.key -set_serial 3 -days 30 -sha256 -extfile leaf.ext -out leaf.pem
for name in root intermediate leaf; do
    openssl x509 -in "$name.pem" -outform DER -out "$name.der"
done
openssl ec -in leaf.key -outform DER -out key.der
"$OUT/ota-check" "$OUT"
