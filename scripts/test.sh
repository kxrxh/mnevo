#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/env.sh"

manifest="$MNEVO_ROOT/core/Cargo.toml"

lint_rust() {
    cargo fmt --manifest-path "$manifest" -- --check
    cargo clippy --locked --manifest-path "$manifest" --all-targets --all-features -- -D warnings
}

lint_swift() {
    xcrun swift format lint --strict --recursive "$MNEVO_ROOT/macos/Package.swift" "$MNEVO_ROOT/macos/Sources" "$MNEVO_ROOT/macos/Tests"
}

test_rust() {
    cargo test --locked --manifest-path "$manifest"
}

build_native_core() {
    cargo build --locked --release --manifest-path "$manifest" --lib
}

case "${1:-}" in
    --lint-rust) lint_rust ;;
    --lint-swift) lint_swift ;;
    --test-rust) test_rust ;;
    --build-core) build_native_core ;;
    ""|--prepare)
        test_rust
        lint_rust
        lint_swift
        build_native_core
        if [[ "${1:-}" != "--prepare" ]]; then mnevo_swift test; fi
        ;;
    *)
        printf 'Unknown check: %s\n' "$1" >&2
        exit 64
        ;;
esac
