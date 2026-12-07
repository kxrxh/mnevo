#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="${CLIPKEEP_BUILD_DIR:-$ROOT/.build}"
export CARGO_TARGET_DIR="$BUILD/target"
cargo test --locked --manifest-path "$ROOT/core/Cargo.toml"
cargo clippy --locked --manifest-path "$ROOT/core/Cargo.toml" --all-targets --all-features -- -D warnings
cargo fmt --manifest-path "$ROOT/core/Cargo.toml" -- --check
"$ROOT/scripts/build.sh"
"$ROOT/Clipkeep.app/Contents/MacOS/Clipkeep" --self-test
