import AppKit
import XCTest

class AppKitTestCase: XCTestCase {
    private static var didFinishLaunching = false

    override func setUpWithError() throws {
        try super.setUpWithError()
        guard Thread.isMainThread else {
            throw TestFailure(message: "AppKit tests must run on the main thread")
        }
        if !AppKitTestCase.didFinishLaunching {
            NSApplication.shared.setActivationPolicy(.accessory)
            NSApplication.shared.finishLaunching()
            AppKitTestCase.didFinishLaunching = true
        }
    }
}

struct TestFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

// Throwing stops the current case before a failed prerequisite can cause a crash.
func require(
    _ condition: @autoclosure () -> Bool, _ message: String = "Assertion failed",
    file: StaticString = #filePath, line: UInt = #line
) throws {
    guard condition() else {
        throw TestFailure(message: "\(message) (\(file):\(line))")
    }
}

func pump(until condition: () -> Bool, timeout: TimeInterval) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() && Date() < deadline {
        autoreleasepool {
            _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
    }
    return condition()
}
