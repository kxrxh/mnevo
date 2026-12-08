#!/bin/bash
set -euo pipefail

usage() {
    printf 'Usage: %s [--notarize]\n' "$0"
    printf 'Default: build a local ZIP and SHA-256 checksum.\n'
    printf 'Notarize: requires MNEVO_SIGNING_IDENTITY and MNEVO_NOTARY_PROFILE.\n'
}

[[ $# -le 1 ]] || { usage >&2; exit 64; }
NOTARIZE=0
case "${1:-}" in
    "") ;;
    --notarize) NOTARIZE=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 64 ;;
esac

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="${CLIPKEEP_BUILD_DIR:-$ROOT/.build}"
OUT="${MNEVO_PACKAGE_DIR:-$BUILD/packages}"
APP="$ROOT/Mnevo.app"
IDENTITY="${MNEVO_SIGNING_IDENTITY:--}"
PROFILE="${MNEVO_NOTARY_PROFILE:-}"
if [[ "$NOTARIZE" == 1 && ( "$IDENTITY" == "-" || -z "$PROFILE" ) ]]; then
    printf 'Set MNEVO_SIGNING_IDENTITY and MNEVO_NOTARY_PROFILE before notarizing.\n' >&2
    exit 64
fi

MNEVO_SIGNING_IDENTITY="$IDENTITY" "$ROOT/scripts/build.sh"
/usr/bin/plutil -lint "$APP/Contents/Info.plist"
codesign --verify --strict "$APP"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
ARCH="$(lipo -archs "$APP/Contents/MacOS/Mnevo")"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { printf 'Invalid bundle version.\n' >&2; exit 1; }
[[ "$ARCH" == "arm64" || "$ARCH" == "x86_64" ]] || { printf 'Expected one native architecture; found %s.\n' "$ARCH" >&2; exit 1; }
mkdir -p "$OUT"
STEM="Mnevo-$VERSION-$ARCH"
SUFFIX="-local"
if [[ "$IDENTITY" != "-" ]]; then SUFFIX="-signed"; fi

if [[ "$NOTARIZE" == 1 ]]; then
    DETAILS="$(codesign -d --verbose=4 "$APP" 2>&1)"
    if ! [[ "$DETAILS" == *"Authority=Developer ID Application:"* ]]; then
        printf 'Notarization requires a Developer ID Application signature.\n' >&2
        exit 1
    fi
    UPLOAD="$OUT/$STEM-upload.zip"
    RESULT="$OUT/$STEM-notary.json"
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$UPLOAD"
    xcrun notarytool submit "$UPLOAD" --keychain-profile "$PROFILE" --wait --output-format json > "$RESULT"
    STATUS="$(/usr/bin/plutil -extract status raw -o - "$RESULT")"
    [[ "$STATUS" == "Accepted" ]] || { printf 'Notarization returned %s. See %s.\n' "$STATUS" "$RESULT" >&2; exit 1; }
    xcrun stapler staple "$APP"
    xcrun stapler validate "$APP"
    spctl --assess --type execute --verbose=2 "$APP"
    rm "$UPLOAD"
    SUFFIX=""
fi

ARCHIVE="$OUT/$STEM$SUFFIX.zip"
codesign --verify --strict "$APP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ARCHIVE"
unzip -tq "$ARCHIVE"
(
    cd "$OUT"
    shasum -a 256 "$STEM$SUFFIX.zip" > "$STEM$SUFFIX.zip.sha256"
)
printf 'Packaged %s\nChecksum %s.sha256\n' "$ARCHIVE" "$ARCHIVE"
if [[ "$NOTARIZE" == 0 ]]; then
    printf 'This package has not been notarized.\n'
fi
