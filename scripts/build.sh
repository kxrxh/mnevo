#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/env.sh"

cargo build --locked --release --manifest-path "$MNEVO_ROOT/core/Cargo.toml" --lib
mnevo_swift build -c release
BIN_DIR="$(mnevo_swift build -c release --show-bin-path)"
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
LINKED_SDK="$(xcrun vtool -show-build "$BIN_DIR/Mnevo" | awk '$1 == "sdk" { print $2 }')"
if [[ "$LINKED_SDK" != "$SDK_VERSION" ]]; then
    printf 'SDK mismatch: linked %s, expected %s. Native controls may use compatibility styling.\n' "$LINKED_SDK" "$SDK_VERSION" >&2
    exit 1
fi

APP="$MNEVO_BUILD_DIR/Mnevo.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Mnevo" "$APP/Contents/MacOS/Mnevo"
cp "$MNEVO_ROOT/macos/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$MNEVO_ROOT/macos/Resources/Mnevo.icns" "$APP/Contents/Resources/Mnevo.icns"
cp "$MNEVO_ROOT/LICENSE" "$APP/Contents/Resources/License.txt"
cp "$MNEVO_ROOT/licenses/THIRD-PARTY.txt" "$APP/Contents/Resources/Third-Party.txt"

IDENTITY="${MNEVO_SIGNING_IDENTITY:--}"
if [[ "$IDENTITY" == "-" ]]; then
    codesign --force --sign - "$APP"
else
    codesign --force --sign "$IDENTITY" --options runtime --timestamp "$APP"
fi
codesign --verify --strict "$APP"
printf 'Built %s\n' "$APP"
