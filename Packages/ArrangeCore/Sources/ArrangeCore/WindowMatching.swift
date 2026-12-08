import Foundation

/// A window that exists right now, as the restore sees it.
public struct LiveWindow: Equatable, Sendable {
    /// An opaque key the app assigns, used to find the real window again.
    public let id: Int
    public let bundleID: String
    public let title: String
    public let indexInApp: Int
    public let isMinimized: Bool
    public let windowNumber: Int?

    public init(id: Int, bundleID: String, title: String, indexInApp: Int, isMinimized: Bool, windowNumber: Int? = nil) {
        self.id = id
        self.bundleID = bundleID
        self.title = title
        self.indexInApp = indexInApp
        self.isMinimized = isMinimized
        self.windowNumber = windowNumber
    }
}

public struct WindowMatch: Equatable, Sendable {
    /// Index into the `saved` array.
    public let savedIndex: Int
    public let liveID: Int

    public init(savedIndex: Int, liveID: Int) {
        self.savedIndex = savedIndex
        self.liveID = liveID
    }
}

public struct WindowMatches: Equatable, Sendable {
    /// Sorted by `savedIndex`.
    public let matches: [WindowMatch]
    /// Indices into the `saved` array with no live window, ascending.
    public let unmatchedSaved: [Int]

    public init(matches: [WindowMatch], unmatchedSaved: [Int]) {
        self.matches = matches
        self.unmatchedSaved = unmatchedSaved
    }
}

/// Pairs saved windows with live ones of the same app (spec §5.5): the same window (by its
/// window-server number) first, then exact title, then a close title, then the order of the
/// app's windows. Each live window is used at most once;
/// live windows left over are not touched.
/// `existingNumbers`: every window number the window server lists now, parked windows included,
/// with the bundle ID of the app that owns it. A saved window whose number still exists and still
/// belongs to its app can only be that window, so live windows with a different known number are
/// ruled out for it. A saved number that no longer exists, or now belongs to another app (numbers
/// start again after a restart), rules nothing out.
///
/// `considered`: the saved indices to try at all (nil: all); the others are neither matched nor
/// listed as unmatched. `indexOrderOnly`: the considered indices the last pass, index order, may
/// pair (nil: all of them; empty: none). Restoring across desktops uses both: number and title
/// matches stand across desktops, index order only within one.
public func matchWindows(saved: [SavedWindow], live: [LiveWindow], existingNumbers: [Int: String] = [:],
                         considered: Set<Int>? = nil, indexOrderOnly: Set<Int>? = nil) -> WindowMatches {
    let candidates = saved.indices.filter { considered?.contains($0) ?? true }
    var pairs: [Int: Int] = [:]   // saved index → live id
    var used = Set<Int>()         // live ids

    func unused(for window: SavedWindow) -> [LiveWindow] {
        let stillExists = window.windowNumber.map { existingNumbers[$0] == window.bundleID } ?? false
        return live.filter { candidate in
            candidate.bundleID == window.bundleID && !used.contains(candidate.id)
                && !(stillExists && candidate.windowNumber != nil && candidate.windowNumber != window.windowNumber)
        }
        .sorted { $0.indexInApp < $1.indexInApp }
    }
    func pair(_ savedIndex: Int, _ window: LiveWindow) {
        pairs[savedIndex] = window.id
        used.insert(window.id)
    }

    // 0. Same window: the window server's number, while the app has kept running.
    for index in candidates {
        let window = saved[index]
        guard let number = window.windowNumber else { continue }
        if let found = unused(for: window).first(where: { $0.windowNumber == number }) {
            pair(index, found)
        }
    }

    // 1. Exact title.
    for index in candidates where pairs[index] == nil {
        let window = saved[index]
        if let found = unused(for: window).first(where: { $0.title == window.title }) {
            pair(index, found)
        }
    }

    // 2. Close title: word overlap of at least half, after removing the app-name suffix.
    for index in candidates where pairs[index] == nil {
        let window = saved[index]
        let savedWords = titleWords(window.title, appName: window.appName)
        var best: (window: LiveWindow, score: Double)?
        for candidate in unused(for: window) {   // ascending index, so ">" keeps the lowest on ties
            let score = similarity(savedWords, titleWords(candidate.title, appName: window.appName))
            if score >= 0.5, score > (best?.score ?? -1) {
                best = (candidate, score)
            }
        }
        if let best { pair(index, best.window) }
    }

    // 3. Index order, per app.
    let ordered = candidates.filter { pairs[$0] == nil && (indexOrderOnly?.contains($0) ?? true) }
    let remainingByApp = Dictionary(grouping: ordered) { saved[$0].bundleID }
    for (_, indices) in remainingByApp {
        let ordered = indices.sorted { (saved[$0].indexInApp, $0) < (saved[$1].indexInApp, $1) }
        for savedIndex in ordered {
            if let window = unused(for: saved[savedIndex]).first { pair(savedIndex, window) }
        }
    }

    let matches = pairs.keys.sorted().map { WindowMatch(savedIndex: $0, liveID: pairs[$0]!) }
    let unmatched = candidates.filter { pairs[$0] == nil }
    return WindowMatches(matches: matches, unmatchedSaved: unmatched)
}

/// Lowercased, trimmed, with a trailing " - <app>" (or en/em dash) removed, split into words.
private func titleWords(_ title: String, appName: String) -> Set<String> {
    var text = title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    let app = appName.lowercased()
    for separator in [" - ", " — ", " – "] where !app.isEmpty && text.hasSuffix(separator + app) {
        text.removeLast(separator.count + app.count)
        break
    }
    let words = text.split { !($0.isLetter || $0.isNumber) }.map(String.init)
    return Set(words)
}

/// Shared words ÷ all words (Jaccard). Two empty sets score 0.
private func similarity(_ a: Set<String>, _ b: Set<String>) -> Double {
    let union = a.union(b)
    guard !union.isEmpty else { return 0 }
    return Double(a.intersection(b).count) / Double(union.count)
}
