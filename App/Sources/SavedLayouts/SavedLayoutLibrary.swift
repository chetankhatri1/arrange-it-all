import AppKit
import ArrangeCore
import os

private let log = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "SavedLayouts")

/// The saved layouts in memory, kept in step with `saved-layouts.json`.
@MainActor
final class SavedLayoutLibrary {
    enum LibraryError: LocalizedError {
        case notLoaded

        var errorDescription: String? {
            "Saved layouts couldn't be read, so changes are turned off to protect them. Quit and reopen Arrange It All to try again."
        }
    }

    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Arrange It All", isDirectory: true)
    }

    private(set) var layouts: [SavedLayout] = []
    var onChange: (() -> Void)?

    private let store: SavedLayoutStore
    /// False until the file has been read (or found missing or set aside), so a file that
    /// couldn't be read is never overwritten.
    private var canWrite = false

    init(store: SavedLayoutStore) {
        self.store = store
    }

    /// Reads the file. Nil if reading failed for a reason other than a damaged file (logged);
    /// changes stay off until the next launch in that case.
    @discardableResult
    func reload() -> LoadResult? {
        defer { onChange?() }
        do {
            let result = try store.load()
            switch result {
            case .loaded(let loaded): layouts = loaded
            case .recovered: layouts = []
            }
            canWrite = true
            return result
        } catch {
            log.error("Reading saved layouts failed: \(error.localizedDescription, privacy: .public)")
            layouts = []
            canWrite = false
            return nil
        }
    }

    /// The layout with this name, ignoring case and surrounding spaces.
    func layout(named name: String) -> SavedLayout? {
        layouts.first { Self.key($0.name) == Self.key(name) }
    }

    /// Replaces the layout with the same name, or adds it at the end, then saves.
    func upsert(_ layout: SavedLayout) throws {
        var updated = layouts
        if let index = updated.firstIndex(where: { Self.key($0.name) == Self.key(layout.name) }) {
            updated[index] = layout
        } else {
            updated.append(layout)
        }
        try write(updated)
    }

    func delete(id: UUID) throws {
        try write(layouts.filter { $0.id != id })
    }

    private func write(_ updated: [SavedLayout]) throws {
        guard canWrite else { throw LibraryError.notLoaded }
        try store.save(updated)
        layouts = updated
        onChange?()
    }

    private static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// A layout from captured windows; frames are stored relative to each window's screen.
    static func makeLayout(id: UUID, name: String, windows: [CapturedWindow], screens: [ScreenInfo],
                           desktops: [SavedScreenDesktops]? = nil) -> SavedLayout {
        SavedLayout(
            id: id,
            name: name,
            createdAt: Date(),
            screens: screens.map { SavedScreen(id: $0.id, frame: $0.frame, visibleFrame: $0.visibleFrame) },
            windows: windows.map { window in
                SavedWindow(
                    bundleID: window.bundleID,
                    appName: window.app.name,
                    title: window.title,
                    indexInApp: window.indexInApp,
                    screenID: window.screen.id,
                    relativeFrame: relativeFrame(of: window.frame, in: window.screen.visibleFrame),
                    absoluteFrame: window.frame,
                    isMinimized: window.isMinimized,
                    windowNumber: window.windowNumber,
                    desktop: window.onEveryDesktop ? nil : window.desktop
                )
            },
            desktops: desktops
        )
    }
}
