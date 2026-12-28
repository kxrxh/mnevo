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

Build output lives in `.build/`. Set `MNEVO_BUILD_DIR` to use another directory. Builds use your Mac's architecture by default. Set `MNEVO_ARCH=arm64` or `MNEVO_ARCH=x86_64` to cross-compile with the corresponding Rust target installed. Tests always run natively; a universal binary is not produced.

## Optional Apple Development builds

Users of [GitHub Releases](https://github.com/kxrxh/mnevo/releases/latest) can install and update Mnevo without Xcode. For local development, create an Apple Development certificate under Xcode → Settings → Apple Accounts → Personal Team → Manage Certificates.

Run this command from the checkout you want to install.

```sh
./scripts/install-local.sh
```

This builds from the current checkout, signs with Apple Development, quits Mnevo, installs it in `/Applications` and reopens it. If you have multiple identities, set `MNEVO_SIGNING_IDENTITY` to the full `Apple Development: …` name. The script checks the new signature against the installed app’s signing requirement after the initial migration from ad-hoc signing.

If Accessibility needs approval on the first switch, use **Open Accessibility** in General. For later updates use **Sign & Update** in Mnevo. This checks the project signature first, signs the staged app on this Mac and verifies that the new signing certificate matches the installed one before replacing anything. A missing key or cancelled Keychain prompt leaves the old app in place. Dragging a release from Finder over a developer build changes its identity.

## Test and format

```sh
./scripts/test.sh
cargo fmt --manifest-path core/Cargo.toml
swift format format --in-place --recursive macos/Package.swift macos/Sources macos/Tests
```

The checks include Rust tests, Clippy, rustfmt, Swift formatting and XCTest. Native tests use temporary storage, private pasteboards and isolated preferences. Run them in a logged-in desktop session.

The [Lint](../.github/workflows/lint.yml) and [Tests](../.github/workflows/tests.yml) workflows run independently on pull requests and pushes to `main`. You can also start either workflow from Actions. Each workflow runs Rust on Linux and Swift on macOS, with separate results and logs.

Clippy, Rust tests and macOS tests each cache their compiled Rust dependencies. The macOS test job also reuses Swift and Clang modules for the same Apple toolchain, SDK and Rust bridge headers. Every run builds the project and runs the checks. The DMG build uses a clean workspace.

To run an individual check locally, pass `--lint-rust`, `--lint-swift` or `--test-rust` to `./scripts/test.sh`. For a focused Swift test, build the native Rust library first.

```sh
./scripts/test.sh --build-core
source scripts/env.sh
mnevo_swift test --filter HistoryStateTests
```

## Find your way around

| Directory | Responsibility |
| --- | --- |
| `core/src/store/` | Capture transactions, history, payloads and maintenance |
| `core/sql/` | SQLite schema and parameterized query files |
| `core/src/ffi.rs` | C boundary used by Swift |
| `macos/Sources/Mnevo/Application/` | Entry point, lifecycle, menus, shortcuts and window coordination |
| `macos/Sources/Mnevo/History/` | History list, search, actions and previews |
| `macos/Sources/Mnevo/Clipboard/` | Pasteboard capture and restore |
| `macos/Sources/Mnevo/Settings/` | Preferences, shortcut recording and the three settings pages |
| `macos/Sources/Mnevo/Storage/` | Swift storage bridge, models and data paths |
| `macos/Sources/Mnevo/Appearance/` | Colors and native surface rendering |
| `macos/Tests/MnevoTests/` | XCTest cases and test-only helpers |

Start at `macos/Sources/Mnevo/Application/Mnevo.swift`. `AppDelegate` owns application state; feature extensions contain the behavior. Runtime database work goes through its single `storageQueue`. The C module is declared in `macos/Sources/MnevoCore/`; the scripts pass the Rust library path to Swift Package Manager.

To follow one clipboard item through the code:

1. [AppLifecycle.swift](../macos/Sources/Mnevo/Application/AppLifecycle.swift) opens storage and starts clipboard monitoring.
2. [ClipboardMonitor.swift](../macos/Sources/Mnevo/Clipboard/ClipboardMonitor.swift) detects a change. [Pasteboard.swift](../macos/Sources/Mnevo/Clipboard/Pasteboard.swift) captures its original formats and prepares small display previews.
3. [Storage.swift](../macos/Sources/Mnevo/Storage/Storage.swift) calls the Rust bridge in [ffi.rs](../core/src/ffi.rs). [capture.rs](../core/src/store/capture.rs) saves the formats in one transaction, with compression and a search index.
4. [HistorySearch.swift](../macos/Sources/Mnevo/History/HistorySearch.swift) loads a page of metadata. Thumbnails and hover previews are fetched separately, keeping original payloads out of the history list.
5. [HistoryActions.swift](../macos/Sources/Mnevo/History/HistoryActions.swift) loads the selected item's original formats and restores them to the macOS clipboard.

After startup, storage work runs on `storageQueue`; AppKit updates return to the main queue. Rust owns the buffers returned through the C bridge, and Swift releases them with the matching `ck_*_free` function.

Update checks run only when requested. A HEAD request follows GitHub’s latest-release redirect to a stable version tag. The installer downloads that tag’s Apple Silicon DMG and its SHA-256 file, verifies the checksum and filename, then mounts the image read-only. The installer checks the disk image signature before mounting and the app signature before replacement. Both must match the public certificate bundled in the installed app. It checks the bundle ID, version and architecture before atomically exchanging the apps. Keep the published asset names and checksum format compatible with [UpdateInstaller.swift](../macos/Sources/Mnevo/Application/UpdateInstaller.swift). A restart helper waits for the old PID to exit so queued saves finish and storage closes before the updated app opens.

Clipboard acquisition and preview generation run on a separate serial `captureQueue`, using an independent native pasteboard reference. Pausing or clearing history invalidates pending reads and cancels queued saves. A save already executing can finish. Transient errors allow two retries while the pasteboard and recording state stay unchanged. Capture and retention cleanup commit in the same transaction.

The database lives at `~/Library/Application Support/Mnevo/history.sqlite`. On first open, the previous unversioned release schema gains a search document map and searchable file URLs in one transaction. Other development schemas remain unsupported. Preserve the C ABI and stored format identifiers when changing storage. Original clipboard formats stay lossless. Thumbnails and preview content have separate limits.

New text captures use search documents of at most 256 KiB of body text each. Prefixes can match across documents, file URLs and the custom name of a single clip. Search relies on documents being inserted in capture order. Clear History and Free Up Space merge both full-text indexes to remove deleted terms. This does not erase filesystem snapshots or backups.

Pins and custom names are metadata. Naming never changes the original clipboard bytes. History pages sort by pin status and capture ID, and return a cursor containing both values. Keep that cursor intact when requesting the next page. Pinned items sit outside all limits and survive Clear History. Unpinning immediately reapplies the limits in the same transaction.

Schema version 2 timestamps existing clips at upgrade. A repeat capture refreshes its timestamp. The age limit uses 24-hour days and runs on startup, capture, unpin, limit changes and an hourly timer. Expired and individually oversized items are removed before the count and byte limits apply. A new clip too large to fit by itself rolls back without evicting earlier clips. The byte limit uses decimal MB and includes compressed formats, thumbnails and previews. Triggers maintain the unpinned byte total. The database file can be larger because it also holds pins, indexes and reusable pages.

Storage uses rollback journaling (`DELETE`) with `synchronous=EXTRA`, chosen for faster image captures in a 100k-entry text/PNG benchmark on macOS. Existing WAL databases are converted by SQLite when opened.

SQL is embedded from `core/sql/`; the build checks every query against the current in-memory schema using the bundled SQLite version. Runtime values are bound separately. The connection caches at most 16 statements and clears their bindings on return. `core/src/error.rs` distinguishes input, state, data and database failures; database errors keep the query filename and original SQLite cause. Row conversions and payload limits are still checked at runtime.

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

The installer contains the app and an Applications shortcut, using Finder's default layout. Building it needs only native macOS tools.

## GitHub Releases

The [DMG release workflow](../.github/workflows/release.yml) runs when you push a version tag such as `v0.3.1`. It calls Lint and Tests on that tag while an Intel Mac runner checks the versions and builds the Apple Silicon DMG. Publishing waits for all three jobs to succeed. The release includes the DMG and its SHA-256 checksum.

Update `CFBundleShortVersionString` in `macos/Resources/Info.plist` and the package version in `core/Cargo.toml` before tagging. Bump `CFBundleVersion` and update `core/Cargo.lock` too. Commit and push those changes, then:

```sh
git tag -a v0.3.1 -m 'Mnevo 0.3.1'
git push origin v0.3.1
```

Tags must use `vX.Y.Z` and match both app and Rust versions. The signing step requires the Actions secret `MNEVO_RELEASE_PRIVATE_KEY` matching [MnevoRelease.pem](../macos/Resources/MnevoRelease.pem). The key goes into a temporary keychain on the runner. The workflow verifies the signed image, the app inside the mounted image and the bundled certificate before publishing. A missing or mismatched key fails the build. Keep the same key and certificate across releases. A key change requires a migration for existing installations. Only new tags publish a release. Updating a tag runs the same checks and saves the installer as an artifact without overwriting the existing release. GitHub supplies source archives from the tag.

You can also run the workflow manually from Actions to check a build. Manual runs save the DMG as a workflow artifact without publishing a release. The release uses a self-signed project certificate. Gatekeeper can still require approval on first launch because the release is not notarized by Apple.

On Apple Silicon, test an update using an older signed app that already contains the same release certificate and the new DMG with its adjacent `.sha256` file. The test only replaces a temporary copy. Use a public build to test without accessing local signing keys.

```sh
MNEVO_TEST_PREVIOUS_APP=/path/to/older/Mnevo.app \
MNEVO_TEST_DMG=/path/to/Mnevo-0.3.11-arm64-local.dmg \
./scripts/test.sh
```

## Signing and notarization

For public macOS distribution, configure a Developer ID Application identity and an existing `notarytool` Keychain profile, then run:

```sh
MNEVO_SIGNING_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
MNEVO_NOTARY_PROFILE='mnevo-notary' \
./scripts/package.sh --notarize
```

That explicit command uploads the app and disk image to Apple, checks acceptance, staples their tickets and verifies them before creating the final checksums. The script does not publish to GitHub.
