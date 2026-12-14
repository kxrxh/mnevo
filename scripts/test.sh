#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/env.sh"

# Rust checks

cargo test --locked --manifest-path "$MNEVO_ROOT/core/Cargo.toml"
cargo clippy --locked --manifest-path "$MNEVO_ROOT/core/Cargo.toml" --all-targets --all-features -- -D warnings
cargo fmt --manifest-path "$MNEVO_ROOT/core/Cargo.toml" -- --check

# Native app checks; XCTest links against the release Rust library.

xcrun swift format lint --strict --recursive "$MNEVO_ROOT/macos/Package.swift" "$MNEVO_ROOT/macos/Sources" "$MNEVO_ROOT/macos/Tests"
cargo build --locked --release --manifest-path "$MNEVO_ROOT/core/Cargo.toml" --lib
if [[ "${1:-}" == "--prepare" ]]; then exit 0; fi
mnevo_swift test
