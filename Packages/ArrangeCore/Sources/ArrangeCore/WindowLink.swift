import CoreGraphics

/// The window server's windows of `pid` that sit exactly where Accessibility says the window
/// is (layer 0, every edge within 2 pt). That is how an Accessibility window is linked to the
/// window server without private API.
private func linked(_ frame: CGRect, pid: Int32, onScreen: [OnScreenWindow]) -> [OnScreenWindow] {
    onScreen.filter { window in
        window.pid == pid && window.layer == 0
            && abs(window.bounds.minX - frame.minX) <= 2 && abs(window.bounds.minY - frame.minY) <= 2
            && abs(window.bounds.maxX - frame.maxX) <= 2 && abs(window.bounds.maxY - frame.maxY) <= 2
    }
}

public struct WindowLink: Equatable, Sendable {
    public let isShowing: Bool
    public let number: Int?

    public init(isShowing: Bool, number: Int?) {
        self.isShowing = isShowing
        self.number = number
    }
}

/// Links one app's Accessibility windows (in its Accessibility order, front first) to the
/// window server's on-screen windows, one to one. A window is showing if an unclaimed on-screen
/// window sits at its frame; minimised windows count as here. With Stage Manager, a parked
/// window can share its frame with one on the stage: the first in Accessibility order gets the
/// on-screen window and the other doesn't. A number is given only when the link is unambiguous.
public func linkWindows(_ windows: [(frame: CGRect, minimized: Bool)], pid: Int32, onScreen: [OnScreenWindow]) -> [WindowLink] {
    let candidates = windows.map { $0.minimized ? [] : linked($0.frame, pid: pid, onScreen: onScreen).map(\.number) }
    var claimed = Set<Int>()
    return windows.indices.map { index in
        if windows[index].minimized { return WindowLink(isShowing: true, number: nil) }
        let mine = candidates[index]
        guard let pick = mine.first(where: { !claimed.contains($0) }) else {
            return WindowLink(isShowing: false, number: nil)
        }
        claimed.insert(pick)
        let shared = candidates.indices.contains { $0 != index && !Set(candidates[$0]).isDisjoint(with: mine) }
        return WindowLink(isShowing: true, number: mine.count == 1 && !shared ? pick : nil)
    }
}

/// The window server's number for the window with this frame, or nil if none or several of
/// the app's windows sit there (two maximised windows of one app can't be told apart).
public func windowNumber(for frame: CGRect, pid: Int32, onScreen: [OnScreenWindow]) -> Int? {
    let candidates = linked(frame, pid: pid, onScreen: onScreen)
    return candidates.count == 1 ? candidates[0].number : nil
}

/// Whether a window Accessibility reports is showing on the current desktop: minimised windows
/// count (they come back from the Dock); any other window only if the window server shows it
/// at the same place. A window in Stage Manager's strip shows only as a small thumbnail, so it
/// doesn't count here.
public func isOnCurrentDesktop(_ frame: CGRect, minimized: Bool, pid: Int32, onScreen: [OnScreenWindow]) -> Bool {
    minimized || !linked(frame, pid: pid, onScreen: onScreen).isEmpty
}

/// Which entries of Stage Manager's strip to bring onto the stage. Each entry is titled with
/// its set's front window, without a trailing " - <app name>" and sometimes shortened in the
/// middle with "…". For each app, in order,
/// the first entry whose title matches one of that app's window titles; each entry once.
public func stripEntriesToStage(entryTitles: [String], appWindowTitles: [[String]]) -> [Int] {
    // The strip leaves out a trailing " - <app name>", so try the title with and without it.
    func forms(_ title: String) -> [String] {
        let separators = [" - ", " — ", " – "]
        let cuts = separators.compactMap { title.range(of: $0, options: .backwards)?.lowerBound }
        guard let cut = cuts.max() else { return [title] }
        return [title, String(title[..<cut])]
    }
    func matches(_ entry: String, _ title: String) -> Bool {
        forms(title).contains { matchesForm(entry, $0) }
    }
    func matchesForm(_ entry: String, _ title: String) -> Bool {
        if entry == title { return true }
        let parts = entry.split(separator: "…", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        let head = String(parts[0]), tail = String(parts[1])
        return title.count > head.count + tail.count && title.hasPrefix(head) && title.hasSuffix(tail)
    }
    var chosen: [Int] = []
    for titles in appWindowTitles {
        guard let index = entryTitles.indices.first(where: { entry in titles.contains { matches(entryTitles[entry], $0) } }),
              !chosen.contains(index)
        else { continue }
        chosen.append(index)
    }
    return chosen
}

/// Layout apps that are running but have no window here and none on another desktop, so a
/// restore should ask them for a new window. Once each, in first-appearance order.
public func appsToReopen(_ layout: SavedLayout, running: [RunningAppInfo], live: [LiveWindow], withWindowsElsewhere: Set<String>) -> [String] {
    let runningIDs = Set(running.compactMap(\.bundleID))
    let withWindows = Set(live.map(\.bundleID))
    var seen = Set<String>()
    return layout.windows.map(\.bundleID).filter { bundleID in
        runningIDs.contains(bundleID) && !withWindows.contains(bundleID)
            && !withWindowsElsewhere.contains(bundleID) && seen.insert(bundleID).inserted
    }
}
