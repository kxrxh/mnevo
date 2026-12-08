#!/bin/bash
set -euo pipefail

usage() {
    printf 'Usage: %s Mnevo.app OUTPUT.dmg\n' "$0"
}

if [[ $# == 1 && ( "$1" == -h || "$1" == --help ) ]]; then
    usage
    exit 0
fi
[[ $# == 2 ]] || { usage >&2; exit 64; }

APP="$1"
if [[ "$(basename "$APP")" != Mnevo.app || ! -f "$APP/Contents/Info.plist" || ! -x "$APP/Contents/MacOS/Mnevo" ]]; then
    printf 'Expected a built Mnevo.app bundle: %s\n' "$APP" >&2
    exit 64
fi
[[ "$2" == *.dmg && ! -d "$2" ]] || { printf 'Output must be a .dmg file.\n' >&2; exit 64; }
APP="$(cd "$(dirname "$APP")" && pwd)/$(basename "$APP")"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LAYOUT="$ROOT/packaging/dmg/DS_Store"
[[ -f "$LAYOUT" ]] || { printf 'Missing DMG window layout: %s\n' "$LAYOUT" >&2; exit 1; }
codesign --verify --strict "$APP"

mkdir -p "$(dirname "$2")"
OUT_DIR="$(cd "$(dirname "$2")" && pwd)"
OUTPUT="$OUT_DIR/$(basename "$2")"
TEMP_DIR="$(mktemp -d "$OUT_DIR/.mnevo-dmg.XXXXXX")"
trap 'rm -rf "$TEMP_DIR"' EXIT
trap 'exit 1' HUP INT TERM
STAGING="$TEMP_DIR/content"
IMAGE="$TEMP_DIR/Mnevo.dmg"
mkdir "$STAGING"
ditto "$APP" "$STAGING/Mnevo.app"
ln -s /Applications "$STAGING/Applications"
cp "$LAYOUT" "$STAGING/.DS_Store"

hdiutil create -quiet -volname Mnevo -srcfolder "$STAGING" -fs HFS+ -format UDZO "$IMAGE"
hdiutil verify "$IMAGE"
mv -f "$IMAGE" "$OUTPUT"
printf 'Created %s\n' "$OUTPUT"
