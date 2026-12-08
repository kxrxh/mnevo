# Building Mnevo

You need macOS, Xcode with Swift 6 or later, and a stable [Rust toolchain](https://rustup.rs). The app targets macOS 13+. Liquid Glass uses macOS 26+ and falls back to Frosted on earlier systems.

## Build and run

```sh
git clone https://github.com/kxrxh/mnevo.git
cd mnevo
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
./scripts/build.sh
open .build/Mnevo.app
```

The `DEVELOPER_DIR` line selects Xcode for this shell; adjust the path if yours is installed elsewhere. XCTest needs full Xcode.

The script builds the Rust static library, compiles the Swift package, creates the app bundle and signs it locally. Move the app to a permanent location such as Applications before enabling Launch at login. Quit an older running copy before replacing it.

Build output lives in `.build/`. Set `MNEVO_BUILD_DIR` to use another directory. The build uses your Mac’s architecture; a universal binary is not produced.

## Test and format

```sh
./scripts/test.sh
cargo fmt --manifest-path core/Cargo.toml
swift format format --in-place --recursive macos/Package.swift macos/Sources macos/Tests
```

The checks include Rust tests, Clippy, rustfmt, Swift formatting and XCTest. Native tests use temporary storage, private pasteboards and isolated preferences. Run them in a logged-in desktop session; macOS may skip the preview-focus check if it refuses activation.

For a focused Swift test after building the Rust library:

```sh
source scripts/env.sh
mnevo_swift test --filter HistoryStateTests
```

## Find your way around

| Directory | Responsibility |
| --- | --- |
| `core/src/store/` | Capture transactions, history, payloads and maintenance |
| `core/sql/` | SQLite schema, migrations and parameterized query files |
| `core/src/ffi.rs` | C boundary used by Swift |
| `macos/Sources/Mnevo/Application/` | Entry point, lifecycle, menus, shortcuts and window coordination |
| `macos/Sources/Mnevo/History/` | History list, search, actions and previews |
| `macos/Sources/Mnevo/Clipboard/` | Pasteboard capture and restore |
| `macos/Sources/Mnevo/Settings/` | Preferences, shortcut recording and the three settings pages |
| `macos/Sources/Mnevo/Storage/` | Swift storage bridge, models and data paths |
| `macos/Sources/Mnevo/Appearance/` | Colors and native surface rendering |
| `macos/Tests/MnevoTests/` | XCTest cases and test-only helpers |

Start at `macos/Sources/Mnevo/Application/Mnevo.swift`. `AppDelegate` owns application state; feature extensions contain the behavior. All database work goes through its single `storageQueue`. The C module is declared in `macos/Sources/MnevoCore/`; the scripts pass the Rust library path to Swift Package Manager.

The database lives at `~/Library/Application Support/Mnevo/history.sqlite`. Preserve the C ABI, stored format identifiers and migration behavior when changing storage. Original clipboard formats stay lossless; thumbnails and preview content have separate limits.

Storage uses rollback journaling (`DELETE`) with `synchronous=EXTRA`, chosen for faster image captures in a 100k-entry text/PNG benchmark on macOS. Existing WAL databases are converted by SQLite when opened.

SQL is embedded from `core/sql/`; the build checks every query against fresh and migrated in-memory schemas using the bundled SQLite version. Runtime values are bound separately. The connection caches at most 16 statements and clears their bindings on return. `core/src/error.rs` distinguishes input, state, data and database failures; database errors keep the query filename and original SQLite cause. Row conversions and payload limits are still checked at runtime.

## Preview without recording

```sh
open .build/Mnevo.app --args --preview
```

Preview mode uses sample history, an in-memory database, a private clipboard and separate preferences. Quit it before opening the app normally. `MNEVO_DATA_DIR` and `MNEVO_SETTINGS_SUITE` can override the data directory and preference suite for development.

## Package

```sh
./scripts/package.sh
```

This creates a versioned DMG and ZIP, each with a SHA-256 checksum, in `.build/packages/`. Open the DMG and drag Mnevo into Applications. Set `MNEVO_PACKAGE_DIR` to change the output directory. Local packages are ad-hoc signed and not notarized.

To package an existing app without rebuilding:

```sh
./scripts/dmg.sh .build/Mnevo.app .build/packages/Mnevo.dmg
```

The installer uses a saved Finder layout in `packaging/dmg/DS_Store`; building it needs only native macOS tools and does not automate Finder.

For public macOS distribution, configure a Developer ID Application identity and an existing `notarytool` Keychain profile, then run:

```sh
MNEVO_SIGNING_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
MNEVO_NOTARY_PROFILE='mnevo-notary' \
./scripts/package.sh --notarize
```

That explicit command uploads the app and disk image to Apple, checks acceptance, staples their tickets and verifies them before creating the final checksums. The script does not publish to GitHub.
