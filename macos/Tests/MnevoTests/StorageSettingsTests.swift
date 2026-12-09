import AppKit
import XCTest

@testable import Mnevo

final class StorageSettingsTests: AppKitTestCase {
    func testUsageIsOnlyLoadedForTheStorageTab() throws {
        let controller = AppDelegate()
        controller.storage = try Storage(path: ":memory:")
        defer { controller.settingsWindow?.close() }

        controller.refreshStorageUsage()
        try require(!controller.storageRefreshPending, "Closed settings must not query usage")
        controller.settingsWindow = SettingsWindowController(settings: controller.settings) {
            _ in nil
        }
        controller.refreshStorageUsage()
        try require(!controller.storageRefreshPending, "The General tab must not query usage")
        controller.settingsWindow?.selectStorageTab()
        controller.refreshStorageUsage()
        try require(controller.storageRefreshPending, "The Storage tab must request usage")
        try require(
            pump(until: { !controller.storageRefreshPending }, timeout: 1),
            "Storage usage did not finish loading")
        try require(controller.settingsWindow?.storageValues["storageCount"]?.stringValue == "0")
    }

    func testStorageDraftsUsageBusyStateAndReset() throws {
        var genericChanges = 0
        let controller = SettingsWindowController(settings: AppSettings()) { _ in
            genericChanges += 1
            return nil
        }
        defer { controller.close() }
        guard let tabs = controller.window?.contentViewController as? NSTabViewController,
            let index = tabs.tabViewItems.firstIndex(where: { $0.label == "Storage" })
        else {
            throw TestFailure(message: "Settings must expose a Storage tab")
        }
        var tabRefreshes = 0
        controller.onRefreshStorage = { tabRefreshes += 1 }
        controller.selectStorageTab()
        try require(
            controller.isStorageTabSelected && tabs.selectedTabViewItemIndex == index
                && tabRefreshes == 1,
            "Selecting Storage must expose its page and request fresh usage")
        tabs.selectedTabViewItemIndex = 0
        try require(
            !controller.isStorageTabSelected,
            "Storage visibility must follow the selected native tab")
        tabs.selectedTabViewItemIndex = index
        try require(
            tabRefreshes == 2,
            "Returning to Storage must refresh usage without replacing the native tab delegate")
        controller.selectStorageTab()
        try require(
            tabRefreshes == 3, "Opening the already-selected Storage tab must request fresh usage")
        let page = tabs.tabViewItems[index].viewController!.view
        func find(_ identifier: String, in view: NSView) -> NSView? {
            if view.identifier?.rawValue == identifier { return view }
            return view.subviews.lazy.compactMap { find(identifier, in: $0) }.first
        }
        guard let limit = find("historyLimit", in: page) as? NSTextField,
            let apply = find("applyHistoryLimit", in: page) as? NSButton,
            let status = find("storageStatus", in: page) as? NSTextField,
            let refresh = find("refreshStorage", in: page) as? NSButton,
            let reveal = find("revealStorage", in: page) as? NSButton,
            let compact = find("compactStorage", in: page) as? NSButton,
            let clear = find("clearStorage", in: page) as? NSButton
        else {
            throw TestFailure(message: "Storage controls are incomplete")
        }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        page.layoutSubtreeIfNeeded()
        guard let scroll = page.subviews.compactMap({ $0 as? NSScrollView }).first else {
            throw TestFailure(message: "Storage scroll view is unavailable")
        }
        for button in [compact, clear] {
            let frame = button.convert(button.bounds, to: scroll.contentView)
            try require(
                scroll.contentView.bounds.insetBy(dx: -1, dy: -1).contains(frame),
                "Storage actions must be visible without scrolling in the default window: \(button.title), \(frame)"
            )
        }
        let compression = ["storageRawBytes", "storageStoredBytes", "storageSavings"].compactMap {
            find($0, in: page)
        }
        let edges = compression.map { $0.convert($0.bounds, to: page).maxX }
        try require(
            edges.count == 3 && (edges.max()! - edges.min()!) <= 1,
            "Compression values must share one trailing edge for comparison: \(edges)")
        var requested: [Int] = []
        controller.onApplyHistoryLimit = { requested.append($0) }
        for invalid in ["not a number", "-1", "1000001"] {
            limit.stringValue = invalid
            apply.performClick(nil)
            try require(
                requested.isEmpty && !status.isHidden && !status.stringValue.isEmpty,
                "Invalid history limits must show an error without reaching storage")
        }
        limit.stringValue = "5000"
        apply.performClick(nil)
        try require(
            requested == [5000] && genericChanges == 0,
            "Apply must send the staged item limit only through its storage callback")
        var other = AppSettings()
        other.fontSize = 15
        controller.update(other)
        try require(
            limit.stringValue == "5000",
            "Unrelated preference changes must preserve a typed storage draft")

        controller.setStorageBusy(true, message: "Compacting…")
        try require(
            !limit.isEnabled && !apply.isEnabled && !refresh.isEnabled && !reveal.isEnabled
                && !compact.isEnabled && !clear.isEnabled,
            "Busy storage operations must disable storage controls")
        func resetButtons(in view: NSView) -> [NSButton] {
            let own = (view as? NSButton).flatMap {
                $0.identifier?.rawValue == "resetAllSettings" ? $0 : nil
            }
            return (own.map { [$0] } ?? []) + view.subviews.flatMap { resetButtons(in: $0) }
        }
        let resets = tabs.tabViewItems.flatMap { resetButtons(in: $0.viewController!.view) }
        try require(
            !resets.isEmpty && resets.allSatisfy { !$0.isEnabled },
            "Busy storage must prevent Reset All Settings policy races on every tab")
        controller.updateStorageUsage(
            StorageUsage(count: 12, rawBytes: 4000, storedBytes: 1000, diskBytes: 8192))
        let count = find("storageCount", in: page) as? NSTextField
        let savings = find("storageSavings", in: page) as? NSTextField
        try require(
            count?.stringValue == "12" && savings?.stringValue.hasPrefix("75%") == true,
            "Storage usage must display supplied item count and compression savings")
        controller.setStorageBusy(false, error: "Disk error")
        try require(
            limit.isEnabled && resets.allSatisfy { $0.isEnabled } && limit.stringValue == "0"
                && status.stringValue == "Disk error" && !status.isHidden,
            "A failed operation must restore controls and the saved policy while showing its error")

        var actions: [String] = []
        controller.onRefreshStorage = { actions.append("refresh") }
        controller.onRevealStorage = { actions.append("reveal") }
        controller.onCompactStorage = { actions.append("compact") }
        controller.onClearStorage = { actions.append("clear") }
        for button in [refresh, reveal, compact, clear] { button.performClick(nil) }
        try require(
            actions == ["refresh", "reveal", "compact", "clear"],
            "Storage buttons must invoke their supplied actions")
        limit.stringValue = "5000"
        let changesBeforeReset = genericChanges
        var confirmations = 0
        controller.onConfirmReset = {
            confirmations += 1
            return false
        }
        resets[0].performClick(nil)
        try require(
            confirmations == 1 && genericChanges == changesBeforeReset
                && limit.stringValue == "5000",
            "Cancelling Reset All Settings must preserve the saved preferences and unapplied draft")
        controller.onConfirmReset = {
            confirmations += 1
            return true
        }
        resets[0].performClick(nil)
        try require(
            confirmations == 2 && genericChanges == changesBeforeReset + 1
                && limit.stringValue == "0",
            "Confirmed Reset All Settings must apply defaults and discard an uncommitted storage limit draft"
        )
    }
}
