# Build and distribute Mnevo

The current build is for Apple silicon and targets macOS 13 or later. It was tested on macOS 27.2.1; macOS 13–26 and Intel hardware have not been exercised. The repository stays private; these commands do not publish a release.

## Local package

Run the checks, then package the app:

```sh
./scripts/test.sh
MNEVO_SIGNING_IDENTITY=- ./scripts/package.sh
```

The default output is `.build/packages/Mnevo-0.3.0-arm64-local.zip` and its `.zip.sha256` checksum. `CLIPKEEP_BUILD_DIR` changes the build directory; `MNEVO_PACKAGE_DIR` changes the package directory. The archive name uses the actual bundle version and executable architecture.

The local package is ad-hoc signed and has not been notarized. Gatekeeper may block it when downloaded on another Mac. Do not present this archive as a notarized public download.

## Developer ID and notarization

Public macOS distribution needs a Developer ID Application identity and notarization credentials configured by the owner. The script uses an existing `notarytool` Keychain profile; it does not create or request credentials.

After configuring those locally, run:

```sh
MNEVO_SIGNING_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
MNEVO_NOTARY_PROFILE='mnevo-notary' \
./scripts/package.sh --notarize
```

This explicit command signs with Hardened Runtime and a timestamp, uploads the archive to Apple, checks for an accepted result, staples and validates the ticket, and runs Gatekeeper assessment. Only then does it create the final `Mnevo-0.3.0-arm64.zip` and checksum. A failed notarization leaves the result JSON in the package directory for diagnosis.

Providing only `MNEVO_SIGNING_IDENTITY` creates a `-signed.zip` archive without uploading it. That archive is still not notarized.

## Install and check

Quit the old copy. Extract the ZIP and move `Mnevo.app` to a permanent location such as `/Applications` before opening it or enabling Launch at login. Keep one installed copy to avoid opening an older build by mistake.

Verify the checksum from the package directory with `shasum -a 256 -c NAME.zip.sha256`. Open the installed app and check:

- The menu-bar icon and global shortcut open history; search, its clear button, copy, and preview work.
- Newest/Older paging stops at the last result. Pausing shows the pause icon/status and resuming captures again.
- Quick Guide, About, and Settings open from their menus; ⌘W closes the active window.
- Saved preferences survive reopening. Appearance changes update the live sample, and Reset All Settings… asks for confirmation.

The local settings and history remain in the user's Library, outside the application bundle. Use `--preview` for a synthetic demonstration with an in-memory database, private clipboard, and separate preferences by default; explicit data-directory and preference-suite overrides are honored.

Before publishing source, the owner still needs to choose the application's redistribution license. Third-party license notices are already included in the source and app bundle.
