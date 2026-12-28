#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/env.sh"

# Rust and Swift components

cargo build --locked --release --manifest-path "$MNEVO_ROOT/core/Cargo.toml" \
    --target "$MNEVO_RUST_TARGET" --lib
mnevo_swift build -c release
BINARY_DIR="$(mnevo_swift build -c release --show-bin-path)"

# Check the SDK stamp before assembling the bundle.

SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
LINKED_SDK="$(xcrun vtool -show-build "$BINARY_DIR/Mnevo" | awk '$1 == "sdk" { print $2 }')"
if [[ "$LINKED_SDK" != "$SDK_VERSION" ]]; then
    printf 'SDK mismatch: linked %s, expected %s. Native controls may use compatibility styling.\n' "$LINKED_SDK" "$SDK_VERSION" >&2
    exit 1
fi

# App bundle and resources

APP_BUNDLE="$MNEVO_BUILD_DIR/Mnevo.app"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BINARY_DIR/Mnevo" "$APP_BUNDLE/Contents/MacOS/Mnevo"
cp "$MNEVO_ROOT/macos/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$MNEVO_ROOT/macos/Resources/Mnevo.icns" "$APP_BUNDLE/Contents/Resources/Mnevo.icns"
cp "$MNEVO_ROOT/LICENSE" "$APP_BUNDLE/Contents/Resources/License.txt"
cp "$MNEVO_ROOT/licenses/THIRD-PARTY.txt" "$APP_BUNDLE/Contents/Resources/Third-Party.txt"
/usr/bin/openssl x509 -in "$MNEVO_ROOT/macos/Resources/MnevoRelease.pem" -outform DER \
    -out "$APP_BUNDLE/Contents/Resources/MnevoRelease.cer"

# Signing

SIGNING_IDENTITY="${MNEVO_SIGNING_IDENTITY:--}"
if [[ "$SIGNING_IDENTITY" == "-" ]]; then
    codesign --force --sign - "$APP_BUNDLE"
elif [[ "$SIGNING_IDENTITY" == "Apple Development:"* ]]; then
    # GitHub installers would replace this Mac's signing identity.
    plutil -insert MnevoLocalSigning -bool YES "$APP_BUNDLE/Contents/Info.plist"
    codesign --force --sign "$SIGNING_IDENTITY" --options runtime --timestamp=none "$APP_BUNDLE"
else
    codesign --force --sign "$SIGNING_IDENTITY" --options runtime --timestamp "$APP_BUNDLE"
fi
codesign --verify --strict "$APP_BUNDLE"
printf 'Built %s\n' "$APP_BUNDLE"
