#!/bin/bash
set -euo pipefail

usage() {
    printf 'Usage: %s [--notarize]\n' "$0"
    printf 'Default: build a local DMG, ZIP and SHA-256 checksums.\n'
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

source "$(dirname "$0")/env.sh"
OUT="${MNEVO_PACKAGE_DIR:-$MNEVO_BUILD_DIR/packages}"
APP="$MNEVO_BUILD_DIR/Mnevo.app"
IDENTITY="${MNEVO_SIGNING_IDENTITY:--}"
PROFILE="${MNEVO_NOTARY_PROFILE:-}"
if [[ "$NOTARIZE" == 1 && ( "$IDENTITY" == "-" || -z "$PROFILE" ) ]]; then
    printf 'Set MNEVO_SIGNING_IDENTITY and MNEVO_NOTARY_PROFILE before notarizing.\n' >&2
    exit 64
fi

notarize() {
    local artifact="$1" result="$2" notarization_status
    xcrun notarytool submit "$artifact" --keychain-profile "$PROFILE" --wait --output-format json > "$result"
    notarization_status="$(/usr/bin/plutil -extract status raw -o - "$result")"
    if [[ "$notarization_status" != Accepted ]]; then
        printf 'Notarization returned %s. See %s.\n' "$notarization_status" "$result" >&2
        exit 1
    fi
}

MNEVO_SIGNING_IDENTITY="$IDENTITY" "$MNEVO_ROOT/scripts/build.sh"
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
    notarize "$UPLOAD" "$RESULT"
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

DISK_IMAGE="$OUT/$STEM$SUFFIX.dmg"
"$MNEVO_ROOT/scripts/dmg.sh" "$APP" "$DISK_IMAGE"
if [[ "$IDENTITY" == "-" ]]; then
    codesign --force --sign - "$DISK_IMAGE"
else
    codesign --force --sign "$IDENTITY" --timestamp "$DISK_IMAGE"
fi
codesign --verify --strict "$DISK_IMAGE"
if [[ "$NOTARIZE" == 1 ]]; then
    notarize "$DISK_IMAGE" "$OUT/$STEM-dmg-notary.json"
    xcrun stapler staple "$DISK_IMAGE"
    xcrun stapler validate "$DISK_IMAGE"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DISK_IMAGE"
fi
(
    cd "$OUT"
    for extension in zip dmg; do
        shasum -a 256 "$STEM$SUFFIX.$extension" > "$STEM$SUFFIX.$extension.sha256"
    done
)
printf 'Packaged %s\nChecksum %s.sha256\n' "$ARCHIVE" "$ARCHIVE"
printf 'Packaged %s\nChecksum %s.sha256\n' "$DISK_IMAGE" "$DISK_IMAGE"
if [[ "$NOTARIZE" == 0 ]]; then
    printf 'These packages have not been notarized.\n'
fi
