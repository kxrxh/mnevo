#!/bin/bash
set -euo pipefail

usage() {
    printf 'Usage: %s Mnevo.app OUTPUT_IMAGE.dmg\n' "$0"
}

if [[ $# == 1 && ( "$1" == -h || "$1" == --help ) ]]; then
    usage
    exit 0
fi
if [[ $# != 2 ]]; then
    usage >&2
    exit 64
fi

# Input validation

APP_BUNDLE="$1"
if [[ "$(basename "$APP_BUNDLE")" != Mnevo.app ||
    ! -f "$APP_BUNDLE/Contents/Info.plist" ||
    ! -x "$APP_BUNDLE/Contents/MacOS/Mnevo" ]]; then
    printf 'Expected a built Mnevo.app bundle: %s\n' "$APP_BUNDLE" >&2
    exit 64
fi
if [[ "$2" != *.dmg || -d "$2" ]]; then
    printf 'Output must be a .dmg file.\n' >&2
    exit 64
fi

APP_BUNDLE="$(cd "$(dirname "$APP_BUNDLE")" && pwd)/$(basename "$APP_BUNDLE")"
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LAYOUT_FILE="$PROJECT_ROOT/packaging/dmg/DS_Store"
if [[ ! -f "$LAYOUT_FILE" ]]; then
    printf 'Missing DMG window layout: %s\n' "$LAYOUT_FILE" >&2
    exit 1
fi
codesign --verify --strict "$APP_BUNDLE"

# Stage all contents without changing an existing output image.

mkdir -p "$(dirname "$2")"
OUTPUT_DIR="$(cd "$(dirname "$2")" && pwd)"
OUTPUT_IMAGE="$OUTPUT_DIR/$(basename "$2")"
TEMP_DIR="$(mktemp -d "$OUTPUT_DIR/.mnevo-dmg.XXXXXX")"
trap 'rm -rf "$TEMP_DIR"' EXIT
trap 'exit 1' HUP INT TERM

STAGING_DIR="$TEMP_DIR/content"
TEMP_IMAGE="$TEMP_DIR/Mnevo.dmg"
mkdir "$STAGING_DIR"
ditto "$APP_BUNDLE" "$STAGING_DIR/Mnevo.app"
ln -s /Applications "$STAGING_DIR/Applications"
cp "$LAYOUT_FILE" "$STAGING_DIR/.DS_Store"

# Replace the output only after the compressed image passes verification.

hdiutil create -quiet -volname Mnevo -srcfolder "$STAGING_DIR" -fs HFS+ -format UDZO "$TEMP_IMAGE"
hdiutil verify "$TEMP_IMAGE"
mv -f "$TEMP_IMAGE" "$OUTPUT_IMAGE"
printf 'Created %s\n' "$OUTPUT_IMAGE"
