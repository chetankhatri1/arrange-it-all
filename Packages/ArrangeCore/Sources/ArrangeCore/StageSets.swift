/// A set in Stage Manager's strip, as its Accessibility button lists it (`AXWindowsIDs`):
/// window-server numbers, front window first (the thumbnail shows at most three), and the pid
/// owning each.
public struct StripEntry: Equatable, Sendable {
    public var windowIDs: [Int]
    public var ownerPIDs: [Int32]
    /// The display whose strip holds it, if known.
    public var displayID: String?

    public init(windowIDs: [Int], ownerPIDs: [Int32], displayID: String? = nil) {
        self.windowIDs = windowIDs
        self.ownerPIDs = ownerPIDs
        self.displayID = displayID
    }
}

/// The strip entry to click so a layout's set comes back whole (clicking a set replaces the
/// stage with all of it): the one holding the most of the layout's saved windows, then the most
/// of its apps, then the most of their windows. Nil if no entry holds a window of a layout app.
public func setEntryToBringBack(entries: [StripEntry], savedNumbers: Set<Int>, layoutPIDs: Set<Int32>) -> Int? {
    let scored = entries.indices.map { index -> (index: Int, saved: Int, apps: Int, windows: Int) in
        let entry = entries[index]
        let layoutOwners = entry.ownerPIDs.filter(layoutPIDs.contains)
        return (index, entry.windowIDs.filter(savedNumbers.contains).count, Set(layoutOwners).count, layoutOwners.count)
    }
    return scored
        .filter { $0.apps > 0 }
        .max { ($0.saved, $0.apps, $0.windows, -$0.index) < ($1.saved, $1.apps, $1.windows, -$1.index) }?
        .index
}

/// The strip entry to Shift-click to add one more of this app's windows to the stage.
/// Shift-click adds only an entry's front window, so the front must be the app's: preferably a
/// window the layout saved. Nil if no entry is fronted by the app. With `display`, only that
/// display's strip counts: a Shift-click adds to the stage of the display whose strip it is.
public func entryToAdd(pid: Int32, entries: [StripEntry], savedNumbers: Set<Int>, display: String? = nil) -> Int? {
    let fronted = entries.indices.filter { entries[$0].ownerPIDs.first == pid && (display == nil || entries[$0].displayID == display) }
    return fronted.first { entries[$0].windowIDs.first.map(savedNumbers.contains) ?? false } ?? fronted.first
}
