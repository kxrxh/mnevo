import AppKit
import ApplicationServices
import Carbon

struct PasteShortcut {
    var hasAccess: () -> Bool = CGPreflightPostEventAccess
    var isTrusted: () -> Bool = AXIsProcessTrusted
    var requestAccess: () -> Bool = CGRequestPostEventAccess
    var frontmostApplication = { NSWorkspace.shared.frontmostApplication }
    var post: (CGEvent, pid_t) -> Void = { $0.postToPid($1) }

    func send(to target: NSRunningApplication, while isCurrent: @escaping () -> Bool) {
        // Activation is asynchronous. Stop if a different app takes focus during the handoff.
        let deadline = DispatchTime.now() + 0.5
        func checkFocus() {
            guard isCurrent(), !target.isTerminated, DispatchTime.now() < deadline else { return }
            let front = frontmostApplication()
            guard front == target else {
                if front == nil || front == .current {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: checkFocus)
                }
                return
            }

            let pid = target.processIdentifier
            let key = CGKeyCode(kVK_ANSI_V)
            guard pid > 0, hasAccess(),
                let down = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true),
                let up = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: false)
            else { return }
            down.flags = .maskCommand
            up.flags = .maskCommand
            post(down, pid)
            post(up, pid)
        }
        DispatchQueue.main.async(execute: checkFocus)
    }
}
