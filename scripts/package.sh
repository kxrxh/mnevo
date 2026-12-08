#!/bin/bash
set -euo pipefail

usage() {
    printf 'Usage: %s [--notarize]\n' "$0"
    printf 'Default: build a local DMG, ZIP and SHA-256 checksums.\n'
    printf 'Notarize: requires MNEVO_SIGNING_IDENTITY and MNEVO_NOTARY_PROFILE.\n'
}

# Package options

if [[ $# -gt 1 ]]; then
    usage >&2
    exit 64
fi
SHOULD_NOTARIZE=0
case "${1:-}" in
    "") ;;
    --notarize)
        SHOULD_NOTARIZE=1
        ;;
    -h|--help)
        usage
        exit 0
        ;;
    *)
        usage >&2
        exit 64
        ;;
esac

source "$(dirname "$0")/env.sh"
PACKAGE_DIR="${MNEVO_PACKAGE_DIR:-$MNEVO_BUILD_DIR/packages}"
APP_BUNDLE="$MNEVO_BUILD_DIR/Mnevo.app"
SIGNING_IDENTITY="${MNEVO_SIGNING_IDENTITY:--}"
NOTARY_PROFILE="${MNEVO_NOTARY_PROFILE:-}"
if [[ "$SHOULD_NOTARIZE" == 1 &&
    ( "$SIGNING_IDENTITY" == "-" || -z "$NOTARY_PROFILE" ) ]]; then
    printf 'Set MNEVO_SIGNING_IDENTITY and MNEVO_NOTARY_PROFILE before notarizing.\n' >&2
    exit 64
fi

notarize() {
    local artifact="$1" result_path="$2" notarization_status
    xcrun notarytool submit "$artifact" \
        --keychain-profile "$NOTARY_PROFILE" \
        --wait --output-format json > "$result_path"
    notarization_status="$(/usr/bin/plutil -extract status raw -o - "$result_path")"
    if [[ "$notarization_status" != Accepted ]]; then
        printf 'Notarization returned %s. See %s.\n' "$notarization_status" "$result_path" >&2
        exit 1
    fi
}

# Build and validate the app before creating distribution files.

MNEVO_SIGNING_IDENTITY="$SIGNING_IDENTITY" "$MNEVO_ROOT/scripts/build.sh"
/usr/bin/plutil -lint "$APP_BUNDLE/Contents/Info.plist"
codesign --verify --strict "$APP_BUNDLE"

VERSION="$(/usr/libexec/PlistBuddy \
    -c 'Print :CFBundleShortVersionString' "$APP_BUNDLE/Contents/Info.plist")"
ARCHITECTURE="$(lipo -archs "$APP_BUNDLE/Contents/MacOS/Mnevo")"
if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf 'Invalid bundle version.\n' >&2
    exit 1
fi
if [[ "$ARCHITECTURE" != "arm64" && "$ARCHITECTURE" != "x86_64" ]]; then
    printf 'Expected one native architecture; found %s.\n' "$ARCHITECTURE" >&2
    exit 1
fi

mkdir -p "$PACKAGE_DIR"
PACKAGE_STEM="Mnevo-$VERSION-$ARCHITECTURE"
PACKAGE_SUFFIX="-local"
if [[ "$SIGNING_IDENTITY" != "-" ]]; then
    PACKAGE_SUFFIX="-signed"
fi

# Staple the app before archiving so ZIP installations can validate offline.

if [[ "$SHOULD_NOTARIZE" == 1 ]]; then
    SIGNATURE_DETAILS="$(codesign -d --verbose=4 "$APP_BUNDLE" 2>&1)"
    if ! [[ "$SIGNATURE_DETAILS" == *"Authority=Developer ID Application:"* ]]; then
        printf 'Notarization requires a Developer ID Application signature.\n' >&2
        exit 1
    fi
    NOTARY_UPLOAD="$PACKAGE_DIR/$PACKAGE_STEM-upload.zip"
    NOTARY_RESULT="$PACKAGE_DIR/$PACKAGE_STEM-notary.json"
    ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$NOTARY_UPLOAD"
    notarize "$NOTARY_UPLOAD" "$NOTARY_RESULT"
    xcrun stapler staple "$APP_BUNDLE"
    xcrun stapler validate "$APP_BUNDLE"
    spctl --assess --type execute --verbose=2 "$APP_BUNDLE"
    rm "$NOTARY_UPLOAD"
    PACKAGE_SUFFIX=""
fi

# Distribution files

ZIP_ARCHIVE="$PACKAGE_DIR/$PACKAGE_STEM$PACKAGE_SUFFIX.zip"
codesign --verify --strict "$APP_BUNDLE"
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_ARCHIVE"
unzip -tq "$ZIP_ARCHIVE"

DISK_IMAGE="$PACKAGE_DIR/$PACKAGE_STEM$PACKAGE_SUFFIX.dmg"
"$MNEVO_ROOT/scripts/dmg.sh" "$APP_BUNDLE" "$DISK_IMAGE"
if [[ "$SIGNING_IDENTITY" == "-" ]]; then
    codesign --force --sign - "$DISK_IMAGE"
else
    codesign --force --sign "$SIGNING_IDENTITY" --timestamp "$DISK_IMAGE"
fi
codesign --verify --strict "$DISK_IMAGE"
if [[ "$SHOULD_NOTARIZE" == 1 ]]; then
    notarize "$DISK_IMAGE" "$PACKAGE_DIR/$PACKAGE_STEM-dmg-notary.json"
    xcrun stapler staple "$DISK_IMAGE"
    xcrun stapler validate "$DISK_IMAGE"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DISK_IMAGE"
fi

# Hash the final signed and, when requested, stapled files.

(
    cd "$PACKAGE_DIR"
    for extension in zip dmg; do
        shasum -a 256 "$PACKAGE_STEM$PACKAGE_SUFFIX.$extension" > "$PACKAGE_STEM$PACKAGE_SUFFIX.$extension.sha256"
    done
)

printf 'Packaged %s\nChecksum %s.sha256\n' "$ZIP_ARCHIVE" "$ZIP_ARCHIVE"
printf 'Packaged %s\nChecksum %s.sha256\n' "$DISK_IMAGE" "$DISK_IMAGE"
if [[ "$SHOULD_NOTARIZE" == 0 ]]; then
    printf 'These packages have not been notarized.\n'
fi
