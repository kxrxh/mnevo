#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/env.sh"

: "${MNEVO_RELEASE_PRIVATE_KEY:?A public release requires the Mnevo signing key}"
APP="$MNEVO_BUILD_DIR/Mnevo.app"
CERT="$MNEVO_ROOT/macos/Resources/MnevoRelease.pem"
WORK="$(cd "$(mktemp -d)" && pwd -P)"
KEYCHAIN="$WORK/release.keychain-db"
cleanup() {
    security delete-keychain "$KEYCHAIN" 2>/dev/null || true
    rm -rf "$WORK"
}
trap cleanup EXIT
umask 077
printf '%s\n' "$MNEVO_RELEASE_PRIVATE_KEY" > "$WORK/key.pem"
unset MNEVO_RELEASE_PRIVATE_KEY
export KEYCHAIN_PASSWORD="$(/usr/bin/openssl rand -hex 32)"
/usr/bin/openssl pkcs12 -export -in "$CERT" -inkey "$WORK/key.pem" -out "$WORK/release.p12" \
    -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1 -passout env:KEYCHAIN_PASSWORD
rm "$WORK/key.pem"
security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    # codesign resolves the chain using the runner's search list even with --keychain.
    security list-keychains -d user -s "$KEYCHAIN" "$HOME/Library/Keychains/login.keychain-db"
fi
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security import "$WORK/release.p12" -k "$KEYCHAIN" -P "$KEYCHAIN_PASSWORD" -T /usr/bin/codesign
rm "$WORK/release.p12"
security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null
unset KEYCHAIN_PASSWORD

/usr/bin/openssl x509 -in "$CERT" -outform DER -out "$WORK/expected.cer"
# codesign accepts the certificate's SHA-1 fingerprint as an exact identity selector.
identity="$(shasum -a 1 "$WORK/expected.cer" | awk '{print toupper($1)}')"
security find-identity -p codesigning "$KEYCHAIN" | grep -F "$identity"
sign=(--force --keychain "$KEYCHAIN" --sign "$identity" --timestamp=none)
if [[ "${1:-}" == --check ]]; then
    codesign "${sign[@]}" --detached "$WORK/probe.sig" "$WORK/expected.cer"
    codesign --verify --detached "$WORK/probe.sig" "$WORK/expected.cer"
    exit 0
fi

VERSION="$(plutil -extract CFBundleShortVersionString raw -o - "$APP/Contents/Info.plist")"
OUTPUT="${MNEVO_PACKAGE_DIR:-$MNEVO_BUILD_DIR/packages}"
# The filename is part of the update protocol used by older releases.
IMAGE="Mnevo-$VERSION-arm64-local.dmg"
test "$(lipo -archs "$APP/Contents/MacOS/Mnevo")" = arm64
test "$(plutil -extract CFBundleIdentifier raw -o - "$APP/Contents/Info.plist")" = dev.kxrxh.mnevo
if plutil -extract MnevoLocalSigning raw -o - "$APP/Contents/Info.plist" &>/dev/null; then
    echo "Refusing to publish a local development build." >&2
    exit 1
fi
mkdir -p "$OUTPUT"
codesign "${sign[@]}" --options runtime "$APP"
"$MNEVO_ROOT/scripts/dmg.sh" "$APP" "$OUTPUT/$IMAGE"
codesign "${sign[@]}" --identifier dev.kxrxh.mnevo.installer "$OUTPUT/$IMAGE"
security delete-keychain "$KEYCHAIN"

verify_signature() {
    codesign --verify --strict --all-architectures "$1"
    codesign -d --extract-certificates="$WORK/signer" "$1"
    cmp "$WORK/expected.cer" "$WORK/signer0"
    rm "$WORK/signer0"
}
verify_signature "$OUTPUT/$IMAGE"
mkdir "$WORK/volume"
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$WORK/volume" "$OUTPUT/$IMAGE"
trap 'hdiutil detach "$WORK/volume" || exit 1; cleanup' EXIT
verify_signature "$WORK/volume/Mnevo.app"
cmp "$WORK/expected.cer" "$WORK/volume/Mnevo.app/Contents/Resources/MnevoRelease.cer"
cmp "$APP/Contents/MacOS/Mnevo" "$WORK/volume/Mnevo.app/Contents/MacOS/Mnevo"
hdiutil detach "$WORK/volume"
trap cleanup EXIT
(cd "$OUTPUT" && shasum -a 256 "$IMAGE" > "$IMAGE.sha256" && shasum -a 256 -c "$IMAGE.sha256")
