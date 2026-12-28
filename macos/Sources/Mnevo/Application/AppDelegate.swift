import AppKit
import Carbon

final class AppDelegate: NSObject {
    // MARK: - Configuration and utility windows

    let clipboard: NSPasteboard
    let settingsStore: SettingsStore?
    var settings: AppSettings
    var settingsWindow: SettingsWindowController?
    var snippetEditor: SnippetNameSheet?
    var helpWindow: HelpWindowController?
    var updateWindow: UpdateWindowController?
    let runningVersion = UpdateVersion.current
    var openShortcutIssue: String?
    var captureIssue: String?

    // MARK: - Application services

    let storageQueue = DispatchQueue(label: "dev.kxrxh.mnevo.storage", qos: .userInitiated)
    let captureQueue = DispatchQueue(label: "dev.kxrxh.mnevo.capture", qos: .utility)
    var storage: Storage!
    var statusItem: NSStatusItem!
    var hotkey: EventHotKeyRef?
    var registeredShortcut: KeyboardShortcut?
    var eventHandler: EventHandlerRef?
    var timer: Timer?
    var expiryTimer: Timer?
    var pasteRestartTimer: Timer?
    var restartApp: () throws -> Void = {
        _ = try launchUpdatedApp(
            Bundle.main.bundleURL, after: ProcessInfo.processInfo.processIdentifier)
        NSApplication.shared.terminate(nil)
    }

    // MARK: - History window controls

    var panel: NSPanel!
    var clearButton: NSButton?
    var pagingControls: NSStackView?
    let search = NSSearchField()
    let table = HistoryTable()
    let message = NSTextField(labelWithString: "")
    let older = NSButton(title: "Older", target: nil, action: nil)
    let newest = NSButton(title: "Newest", target: nil, action: nil)
    let retryButton = NSButton(title: "Try Again", target: nil, action: nil)

    // MARK: - History and capture state

    var hasMore = false
    var historyLoadFailed = false
    var requestedQuery: String?
    var rows: [HistoryEntry] = []
    var lastCount = 0
    var recording = true
    var capturePending = false
    var captureGeneration = 0
    var shuttingDown = false
    var restoreID: UUID?
    var restoring: Bool { restoreID != nil }
    var captureRetryCount = 0
    var pendingSave: DispatchWorkItem?
    var refreshAfterEditing = false
    var retentionIssue: String?
    var resultsReady = false
    var renderedQuery: String?
    var renderedCursor: HistoryCursor?
    var copyAfterSearch: Int?
    var pendingHistoryRow = 0
    var cursor: HistoryCursor?
    var nextCursor: HistoryCursor?
    var pendingHistoryPoint: NSPoint?
    var storageOperationPending = false
    var storageRefreshPending = false
    var pendingSearch: DispatchWorkItem?
    var generation = 0
    var previousApp: NSRunningApplication?
    var pasteShortcut = PasteShortcut()

    // MARK: - Thumbnail cache

    let images = NSCache<NSNumber, NSImage>()
    var pendingImages: [Int64: Int] = [:]
    var imageGeneration = 0

    // MARK: - Event monitors and menus

    var keyMonitor: Any?
    var accessibilityObserver: NSObjectProtocol?
    let emptyLabel = NSTextField(labelWithString: "Copy something to start your history.")
    let optionsButton = NSButton()
    let statusMenu = NSMenu(title: "Mnevo")

    // MARK: - Hover preview

    var previewPane: PreviewPane?
    var pendingPreview: DispatchWorkItem?
    var previewGeneration = 0
    var hoveredID: Int64?
    var shownPreviewID: Int64?
    let preview = CommandLine.arguments.contains("--preview")

    // MARK: - Lifetime

    init(clipboard: NSPasteboard = .general, settingsStore: SettingsStore? = nil) {
        self.clipboard = clipboard
        self.settingsStore = settingsStore
        self.settings = settingsStore?.value ?? AppSettings()
        super.init()
    }

    deinit {
        pasteRestartTimer?.invalidate()
        expiryTimer?.invalidate()
        releaseHotkeys()
        if let accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver)
        }
    }
}
