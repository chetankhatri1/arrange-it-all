import CoreGraphics

public struct RunningAppInfo: Equatable, Sendable {
    public let pid: Int32
    public let bundleID: String?
    public let name: String
    /// A normal app with a Dock icon (not a background or menu-bar-only app).
    public let isRegular: Bool
    public let isHidden: Bool

    public init(pid: Int32, bundleID: String?, name: String, isRegular: Bool, isHidden: Bool) {
        self.pid = pid
        self.bundleID = bundleID
        self.name = name
        self.isRegular = isRegular
        self.isHidden = isHidden
    }
}

/// A window the window server says is on screen now.
public struct OnScreenWindow: Equatable, Sendable {
    public let pid: Int32
    public let layer: Int
    public let bounds: CGRect
    public let alpha: Double
    /// The window server's number for the window, fixed for the window's lifetime.
    public let number: Int

    public init(pid: Int32, layer: Int, bounds: CGRect, alpha: Double, number: Int) {
        self.pid = pid
        self.layer = layer
        self.bounds = bounds
        self.alpha = alpha
        self.number = number
    }
}

public enum LaunchFailure: Equatable, Sendable {
    case notInstalled, noWindow
}

public enum SkipReason: Equatable, Sendable {
    case notInstalled, noWindow
    case windowsNotFound(Int)
    case stillInStrip(Int)
    /// The window server still lists these windows for the app, but they aren't on this desktop.
    case onAnotherDesktop(Int)
}

public struct SkippedApp: Equatable, Sendable {
    public let appName: String
    public let reason: SkipReason

    public init(appName: String, reason: SkipReason) {
        self.appName = appName
        self.reason = reason
    }
}

public struct PlannedMove: Equatable, Sendable {
    public let liveID: Int
    public let frame: CGRect
    public let unminimize: Bool

    public init(liveID: Int, frame: CGRect, unminimize: Bool) {
        self.liveID = liveID
        self.frame = frame
        self.unminimize = unminimize
    }
}

public struct RestorePlan: Equatable, Sendable {
    public let moves: [PlannedMove]
    /// Pids of the layout's apps that are hidden, ascending.
    public let unhide: [Int32]
    /// Pids of other apps with visible windows, ascending. Hidden, never quit.
    public let hide: [Int32]
    public let skipped: [SkippedApp]

    public init(moves: [PlannedMove], unhide: [Int32], hide: [Int32], skipped: [SkippedApp]) {
        self.moves = moves
        self.unhide = unhide
        self.hide = hide
        self.skipped = skipped
    }
}

/// Bundle IDs in the layout with no running app, once each, in first-appearance order.
public func appsToLaunch(_ layout: SavedLayout, running: [RunningAppInfo]) -> [String] {
    let runningIDs = Set(running.compactMap(\.bundleID))
    var seen = Set<String>()
    return layout.windows.map(\.bundleID).filter { !runningIDs.contains($0) && seen.insert($0).inserted }
}

/// Pids of regular apps (not this one) with at least one real window on screen: layer 0,
/// not transparent, at least 100×100 pt.
public func appsWithVisibleWindows(_ windows: [OnScreenWindow], apps: [RunningAppInfo], selfPID: Int32) -> Set<Int32> {
    let regular = Set(apps.filter(\.isRegular).map(\.pid)).subtracting([selfPID])
    return Set(windows.filter { window in
        window.layer == 0 && window.alpha > 0
            && window.bounds.width >= 100 && window.bounds.height >= 100
            && regular.contains(window.pid)
    }.map(\.pid))
}

/// What a restore will do (spec §5.5), from snapshots of the current state. `parked` holds
/// live windows still in Stage Manager's strip: they are reported, not moved.
public func planRestore(layout: SavedLayout, screens: [ScreenInfo], apps: [RunningAppInfo], live: [LiveWindow],
                        visibleAppPIDs: Set<Int32>, launchFailures: [String: LaunchFailure], parked: Set<Int> = [], existingNumbers: [Int: String] = [:]) -> RestorePlan {
    let liveByID = Dictionary(live.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let result = matchWindows(saved: layout.windows, live: live, existingNumbers: existingNumbers)

    // Windows still parked in Stage Manager's strip can't be placed; count them per app.
    var inStrip: [String: Int] = [:]
    let reachable = result.matches.filter { match in
        guard parked.contains(match.liveID) else { return true }
        inStrip[layout.windows[match.savedIndex].bundleID, default: 0] += 1
        return false
    }
    let moves: [PlannedMove] = reachable.compactMap { match in
        let saved = layout.windows[match.savedIndex]
        guard let frame = restoreFrame(relative: saved.relativeFrame, savedScreenID: saved.screenID, screens: screens) else {
            return nil
        }
        let liveMinimized = liveByID[match.liveID]?.isMinimized ?? false
        return PlannedMove(liveID: match.liveID, frame: frame, unminimize: !saved.isMinimized && liveMinimized)
    }

    let layoutBundles = Set(layout.windows.map(\.bundleID))
    let layoutApps = apps.filter { $0.bundleID.map(layoutBundles.contains) ?? false }
    let unhide = layoutApps.filter(\.isHidden).map(\.pid).sorted()
    // Hide the rest only if something of the layout was placed here: restoring from a desktop
    // the layout's windows aren't on must not leave the user with nothing showing.
    let hide = moves.isEmpty ? [] : visibleAppPIDs.subtracting(layoutApps.map(\.pid)).sorted()

    // An unmatched window whose number the window server still lists for its app is on another
    // desktop for certain; any other may have been closed.
    var unmatchedCount: [String: Int] = [:]
    var elsewhereCount: [String: Int] = [:]
    for index in result.unmatchedSaved {
        let window = layout.windows[index]
        if let number = window.windowNumber, existingNumbers[number] == window.bundleID {
            elsewhereCount[window.bundleID, default: 0] += 1
        } else {
            unmatchedCount[window.bundleID, default: 0] += 1
        }
    }
    var skipped: [SkippedApp] = []
    var seen = Set<String>()
    for window in layout.windows where seen.insert(window.bundleID).inserted {
        switch launchFailures[window.bundleID] {
        case .notInstalled?:
            skipped.append(SkippedApp(appName: window.appName, reason: .notInstalled))
        case .noWindow?:
            skipped.append(SkippedApp(appName: window.appName, reason: .noWindow))
        case nil:
            if let count = inStrip[window.bundleID] {
                skipped.append(SkippedApp(appName: window.appName, reason: .stillInStrip(count)))
            }
            if let count = unmatchedCount[window.bundleID] {
                skipped.append(SkippedApp(appName: window.appName, reason: .windowsNotFound(count)))
            }
            if let count = elsewhereCount[window.bundleID] {
                skipped.append(SkippedApp(appName: window.appName, reason: .onAnotherDesktop(count)))
            }
        }
    }

    return RestorePlan(moves: moves, unhide: unhide, hide: hide, skipped: skipped)
}

/// The notice after a restore: nil when everything was restored.
public func restoreSummary(_ plan: RestorePlan, layoutName: String) -> String? {
    guard !plan.skipped.isEmpty else { return nil }
    let details = plan.skipped.compactMap(skipDetail)
    let elsewhere = plan.skipped.compactMap { app -> (name: String, count: Int)? in
        if case .onAnotherDesktop(let count) = app.reason { return (app.appName, count) }
        return nil
    }
    let elsewhereCount = elsewhere.reduce(0) { $0 + $1.count }
    var text = "Restored \(layoutName): \(windowCount(plan.moves.count))"
    if !details.isEmpty { text += ", \(details.count) skipped (\(details.joined(separator: "; ")))" }
    if elsewhereCount > 0 {
        text += ". \(windowCount(elsewhereCount)) \(elsewhereCount == 1 ? "is" : "are") on another desktop (\(elsewhere.map(\.name).joined(separator: ", "))): go to it and choose \(layoutName) again"
    }
    return text
}

/// "1 window" or "3 windows".
func windowCount(_ count: Int) -> String { count == 1 ? "1 window" : "\(count) windows" }

/// How a notice words one skipped app. Nil for windows on another desktop, which notices group
/// into a sentence of their own.
func skipDetail(_ app: SkippedApp) -> String? {
    switch app.reason {
    case .notInstalled: return "\(app.appName) isn't installed"
    case .noWindow: return "\(app.appName) didn't open a window"
    case .windowsNotFound(let count): return "\(app.appName): \(windowCount(count)) not found, maybe closed or on another desktop"
    case .stillInStrip(let count): return "\(app.appName): \(windowCount(count)) left in Stage Manager's strip, Shift-click \(count == 1 ? "it" : "them") to add \(count == 1 ? "it" : "them")"
    case .onAnotherDesktop: return nil
    }
}
