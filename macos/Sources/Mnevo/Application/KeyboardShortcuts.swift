import AppKit
import Carbon

extension AppDelegate {
    // MARK: - Global shortcut registration

    func releaseHotkeys() {
        if let hotkey { UnregisterEventHotKey(hotkey) }
        hotkey = nil
        registeredShortcut = nil
        if let eventHandler { RemoveEventHandler(eventHandler) }
        eventHandler = nil
    }

    func setupHotkey() {
        openShortcutIssue = replaceOpenShortcut(settings.openShortcut)
        updateHistoryStatus()
    }

    func replaceOpenShortcut(_ shortcut: KeyboardShortcut?) -> String? {
        if shortcut == registeredShortcut && (shortcut == nil || hotkey != nil) { return nil }
        guard let shortcut else {
            if let hotkey { UnregisterEventHotKey(hotkey) }
            hotkey = nil
            registeredShortcut = nil
            return nil
        }

        if eventHandler == nil {
            var eventType = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let callback: EventHandlerUPP = { _, _, context in
                guard let context else { return OSStatus(eventNotHandledErr) }
                Unmanaged<AppDelegate>.fromOpaque(context).takeUnretainedValue().showHistory(
                    at: NSEvent.mouseLocation)
                return noErr
            }
            let installationResult = InstallEventHandler(
                GetApplicationEventTarget(), callback, 1, &eventType,
                Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
            guard installationResult == noErr else {
                return "Global shortcuts are unavailable. Use the menu-bar icon."
            }
        }

        var replacement: EventHotKeyRef?
        let identifier = EventHotKeyID(signature: OSType(0x4D4E_4556), id: 1)
        let registrationResult = RegisterEventHotKey(
            UInt32(shortcut.keyCode), shortcut.carbonModifiers, identifier,
            GetApplicationEventTarget(), 0, &replacement)
        guard registrationResult == noErr else {
            return
                "\(shortcut.displayName) is already in use or unavailable. Choose another Open shortcut."
        }
        if let hotkey { UnregisterEventHotKey(hotkey) }
        hotkey = replacement
        registeredShortcut = shortcut
        return nil
    }

    // MARK: - History-window shortcuts

    func handleLocalShortcut(_ event: NSEvent) -> Bool {
        guard snippetEditor == nil, panel?.attachedSheet == nil else { return false }
        let editor = panel?.firstResponder as? NSTextView
        let editingSearch = editor?.isFieldEditor == true
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let functionKeys: Set<UInt16> = [
            122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80,
            90,
        ]
        let nativeEdit =
            flags.contains(.command)
            && [UInt16(0), 6, 7, 8, 9, 16, 51, 117].contains(event.keyCode)
        let textInput =
            !flags.contains(.command) && !functionKeys.contains(event.keyCode)
            && (flags.contains(.option) || (!flags.contains(.control) || event.keyCode != 49))
        let protectsSearch = editingSearch && (nativeEdit || textInput)
        let emptySearchSpace =
            editingSearch && event.keyCode == 49 && flags.isEmpty
            && editor?.string.isEmpty == true && editor?.hasMarkedText() == false
        if settings.previewShortcut?.matches(event) == true && (!protectsSearch || emptySearchSpace)
        {
            previewSelected(nil)
            return true
        }
        if settings.deleteShortcut?.matches(event) == true && !protectsSearch {
            if resultsReady { deleteSelected(nil) }
            return true
        }
        return false
    }
}
