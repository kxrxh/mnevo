import Foundation

func launchUpdatedApp(_ bundleURL: URL, after pid: Int32) throws -> Process {
    guard pid > 1 else { throw MnevoError(message: "Couldn’t prepare Mnevo to restart.") }
    let helper = Process()
    helper.executableURL = URL(fileURLWithPath: "/bin/sh")
    // Launch Services handles approval for the replacement after the old app has closed storage.
    helper.arguments = [
        "-c",
        #"""
        attempts=0
        while kill -0 "$1" 2>/dev/null; do
            attempts=$((attempts + 1))
            [ "$attempts" -lt 150 ] || exit 1
            /bin/sleep 0.1
        done
        exec /usr/bin/open -n "$2"
        """#,
        "mnevo-relaunch", String(pid), bundleURL.path,
    ]
    helper.standardOutput = FileHandle.nullDevice
    helper.standardError = FileHandle.nullDevice
    try helper.run()
    return helper
}
