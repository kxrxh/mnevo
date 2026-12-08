#!/bin/bash

# Shared build paths

MNEVO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MNEVO_BUILD_DIR="${MNEVO_BUILD_DIR:-${CLIPKEEP_BUILD_DIR:-$MNEVO_ROOT/.build}}"
mkdir -p "$MNEVO_BUILD_DIR"
MNEVO_BUILD_DIR="$(cd "$MNEVO_BUILD_DIR" && pwd)"

MNEVO_ARCH="${MNEVO_ARCH:-$(uname -m)}"
case "$MNEVO_ARCH" in
    arm64) MNEVO_RUST_TARGET=aarch64-apple-darwin ;;
    x86_64) MNEVO_RUST_TARGET=x86_64-apple-darwin ;;
    *)
        printf 'Unsupported release architecture: %s\n' "$MNEVO_ARCH" >&2
        return 64
        ;;
esac
export MNEVO_ARCH

export CARGO_TARGET_DIR="$MNEVO_BUILD_DIR/target"
export MACOSX_DEPLOYMENT_TARGET=13.0
export CLANG_MODULE_CACHE_PATH="$MNEVO_BUILD_DIR/clang-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$MNEVO_BUILD_DIR/swift-module-cache"

# SwiftPM links the Rust library and uses the same caches for builds and tests.
mnevo_swift() {
    local sdk_path sdk_version
    sdk_path="$(xcrun --sdk macosx --show-sdk-path)"
    sdk_version="$(xcrun --sdk macosx --show-sdk-version)"

    # Tests stay native even when the distribution targets another architecture.
    local library_dir="$CARGO_TARGET_DIR/release"
    if [[ "$1" == build ]]; then
        library_dir="$CARGO_TARGET_DIR/$MNEVO_RUST_TARGET/release"
    fi
    local swift_args=(-Xlinker -L -Xlinker "$library_dir")
    if [[ "$1" == build ]]; then
        # SwiftPM can stamp the deployment target as the SDK, changing AppKit's control style.
        swift_args+=(
            --triple "$MNEVO_ARCH-apple-macosx$MACOSX_DEPLOYMENT_TARGET"
            -Xlinker -platform_version
            -Xlinker macos
            -Xlinker "$MACOSX_DEPLOYMENT_TARGET"
            -Xlinker "$sdk_version"
        )
    fi

    xcrun swift "$@" --package-path "$MNEVO_ROOT/macos" \
        --scratch-path "$MNEVO_BUILD_DIR/swift" \
        --cache-path "$MNEVO_BUILD_DIR/swift-cache" \
        --config-path "$MNEVO_BUILD_DIR/swift-config" \
        --security-path "$MNEVO_BUILD_DIR/swift-security" \
        --sdk "$sdk_path" \
        "${swift_args[@]}"
}
