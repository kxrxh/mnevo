#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="${CLIPKEEP_BUILD_DIR:-$ROOT/.build}"
mkdir -p "$BUILD"
export CARGO_TARGET_DIR="$BUILD/target"
export MACOSX_DEPLOYMENT_TARGET=13.0
cargo build --locked --release --manifest-path "$ROOT/core/Cargo.toml" --examples --lib
APP="$ROOT/Mnevo.app"
mkdir -p "$APP/Contents/MacOS"
swiftc -O -target "$(uname -m)-apple-macos13.0" -swift-version 5 -module-cache-path "$BUILD/swift-cache" \
    -import-objc-header "$ROOT/native/Core.h" \
    "$ROOT/native/Settings.swift" "$ROOT/native/SettingsWindow.swift" "$ROOT/native/SettingsTests.swift" "$ROOT/native/Appearance.swift" "$ROOT/native/AppSettingsTests.swift" "$ROOT/native/StoragePaths.swift" "$ROOT/native/StoragePathTests.swift" "$ROOT/native/Preview.swift" "$ROOT/native/Views.swift" "$ROOT/native/Help.swift" "$ROOT/native/Clipboard.swift" "$ROOT/native/Storage.swift" "$ROOT/native/Tests.swift" "$ROOT/native/ReleaseTests.swift" "$ROOT/native/GeometryTests.swift" "$ROOT/native/App.swift" \
    "$CARGO_TARGET_DIR/release/libclipkeep_core.a" \
    -framework AppKit -framework Carbon -framework Security -framework ServiceManagement \
    -o "$APP/Contents/MacOS/Mnevo"
cp "$ROOT/native/Info.plist" "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp "$ROOT/native/Resources/Mnevo.icns" "$APP/Contents/Resources/Mnevo.icns"
cp "$ROOT/THIRD-PARTY-NOTICES.txt" "$APP/Contents/Resources/THIRD-PARTY-NOTICES.txt"
IDENTITY="${MNEVO_SIGNING_IDENTITY:--}"
if [[ "$IDENTITY" == "-" ]]; then
    codesign --force --sign - "$APP"
else
    codesign --force --sign "$IDENTITY" --options runtime --timestamp "$APP"
fi
codesign --verify --strict "$APP"
printf 'Built %s\n' "$APP"
