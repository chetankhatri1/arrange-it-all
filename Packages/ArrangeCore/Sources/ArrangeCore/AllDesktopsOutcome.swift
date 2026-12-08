/// What a restore across all desktops did, for its notice.
public struct AllDesktopsOutcome: Equatable, Sendable {
    public var placed: Int
    /// Desktops where at least one window was placed.
    public var desktops: Int
    /// One app name per window placed on another desktop or screen than when saved.
    public var elsewhereApps: [String]
    /// As in a one-desktop restore, except that `.onAnotherDesktop` means the window still
    /// exists but wasn't on any desktop visited.
    public var skipped: [SkippedApp]
    /// Saved desktops with windows that weren't found.
    public var missing: [DesktopKey]
    public var stopped: SweepStop?

    public init(placed: Int = 0, desktops: Int = 0, elsewhereApps: [String] = [], skipped: [SkippedApp] = [],
                missing: [DesktopKey] = [], stopped: SweepStop? = nil) {
        self.placed = placed
        self.desktops = desktops
        self.elsewhereApps = elsewhereApps
        self.skipped = skipped
        self.missing = missing
        self.stopped = stopped
    }
}

/// Saved desktops of connected screens that held windows but that no visited desktop was taken
/// to be: they have gone, for example after desktops were removed. A disconnected screen's
/// desktops aren't listed; its windows follow the missing-screen rule.
public func missingDesktops(layout: SavedLayout, claimed: Set<DesktopKey>, connected: Set<String>) -> [DesktopKey] {
    Set(layout.windows.compactMap(\.desktopKey))
        .filter { connected.contains($0.screenID) && !claimed.contains($0) }
        .sorted()
}

/// The apps to hide after a restore across desktops (Stage Manager off): those showing on the
/// covered desktops that the layout doesn't have anywhere. Nothing if the sweep was stopped: the
/// user has started working.
public func appsToHideAfterSweep(visibleOnCoveredDesktops: Set<Int32>, layoutPIDs: Set<Int32>, stopped: SweepStop?) -> [Int32] {
    guard stopped == nil else { return [] }
    return visibleOnCoveredDesktops.subtracting(layoutPIDs).sorted()
}

/// The notice after a restore across desktops: nil when everything was restored.
///
/// After a stopped sweep, windows not found aren't listed: they may be on the desktops it didn't
/// reach, which the last sentence already says.
public func allDesktopsSummary(_ outcome: AllDesktopsOutcome, layoutName: String, screenNames: [String: String]) -> String? {
    let skipped = outcome.stopped == nil ? outcome.skipped : outcome.skipped.filter { app in
        switch app.reason {
        case .onAnotherDesktop, .windowsNotFound: return false
        case .notInstalled, .noWindow, .stillInStrip: return true
        }
    }
    let details = skipped.compactMap(skipDetail)
    let notVisited = skipped.compactMap { app -> (name: String, count: Int)? in
        if case .onAnotherDesktop(let count) = app.reason { return (app.appName, count) }
        return nil
    }
    let notVisitedCount = notVisited.reduce(0) { $0 + $1.count }
    guard !details.isEmpty || notVisitedCount > 0 || !outcome.elsewhereApps.isEmpty || !outcome.missing.isEmpty
            || outcome.stopped != nil else { return nil }

    var head = outcome.placed == 0 && outcome.stopped != nil
        ? "Didn't restore \(layoutName)"
        : "Restored \(layoutName): \(windowCount(outcome.placed)) on \(outcome.desktops == 1 ? "1 desktop" : "\(outcome.desktops) desktops")"
    if !details.isEmpty { head += ", \(details.count) skipped (\(details.joined(separator: "; ")))" }
    var sentences = [head]
    if notVisitedCount > 0 {
        sentences.append("\(windowCount(notVisitedCount)) \(notVisitedCount == 1 ? "wasn't" : "weren't") on any desktop it visited (\(notVisited.map(\.name).joined(separator: ", ")))")
    }
    if !outcome.elsewhereApps.isEmpty {
        let count = outcome.elsewhereApps.count
        var apps: [String] = []
        for app in outcome.elsewhereApps where !apps.contains(app) { apps.append(app) }
        let one = count == 1
        sentences.append("\(count) \(one ? "was" : "were") on another desktop or screen than when saved (\(apps.joined(separator: ", "))), and \(one ? "was" : "were") arranged where \(one ? "it is" : "they are")")
    }
    for key in outcome.missing {
        sentences.append("Desktop \(key.number) of \(screenNames[key.screenID] ?? "a screen") isn't there any more")
    }
    switch outcome.stopped {
    case nil: break
    case .userTookOver?: sentences.append("Stopped because the mouse or keyboard was used, so some desktops weren't arranged")
    case _?: sentences.append("Stopped because a desktop switch didn't go as expected, so some desktops weren't arranged")
    }
    return sentences.joined(separator: ". ")
}
