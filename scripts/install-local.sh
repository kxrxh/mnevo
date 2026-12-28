#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/env.sh"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export MNEVO_SIGNING_IDENTITY="${MNEVO_SIGNING_IDENTITY:-Apple Development:}"
if [[ "$MNEVO_SIGNING_IDENTITY" != "Apple Development:"* ]]; then
    printf 'Choose an Apple Development identity from Xcode.\n' >&2
    exit 64
fi

"$MNEVO_ROOT/scripts/build.sh"
APP="$MNEVO_BUILD_DIR/Mnevo.app"
DESTINATION=/Applications/Mnevo.app
codesign --verify --strict \
    -R='identifier "dev.kxrxh.mnevo" and anchor apple generic and certificate leaf[subject.CN] = "Apple Development:"*' "$APP"

if [[ -e "$DESTINATION" ]]; then
    codesign --verify --strict -R='identifier "dev.kxrxh.mnevo"' "$DESTINATION"
    # Allow the initial migration from ad-hoc signing. Keep the same identity after that.
    requirement="$(codesign -d -r- "$DESTINATION" 2>/dev/null)"
    if [[ "$requirement" != "# designated => cdhash "* ]]; then
        if [[ "$requirement" != "designated => "* ]] ||
            ! codesign --verify --strict "-R=${requirement#designated => }" "$APP"; then
            printf 'Signing identity changed. Choose the original MNEVO_SIGNING_IDENTITY.\n' >&2
            exit 1
        fi
    fi
fi

xcrun swift - "$APP" "$DESTINATION" <<'SWIFT'
import AppKit

let files = FileManager.default
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let target = URL(fileURLWithPath: CommandLine.arguments[2])
let staging = try files.url(
    for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
defer { try? files.removeItem(at: staging) }
let candidate = staging.appendingPathComponent("Mnevo.app")
try files.copyItem(at: source, to: candidate)

let running = NSRunningApplication.runningApplications(withBundleIdentifier: "dev.kxrxh.mnevo")
if running.count > 1 || running.contains(where: { $0.bundleURL?.path != target.path }) {
    print("Quit other copies of Mnevo before installing.")
    exit(1)
}
if let app = running.first {
    guard app.terminate() else {
        print("Could not ask Mnevo to quit.")
        exit(1)
    }
    let deadline = Date().addingTimeInterval(10)
    while !app.isTerminated && Date() < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    }
    guard app.isTerminated else {
        print("Mnevo did not quit.")
        exit(1)
    }
}
let flags = files.fileExists(atPath: target.path) ? RENAME_SWAP : RENAME_EXCL
guard renamex_np(candidate.path, target.path, UInt32(flags)) == 0 else {
    perror("Could not install Mnevo")
    exit(1)
}
SWIFT
open "$DESTINATION"
