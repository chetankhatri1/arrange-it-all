import CoreGraphics

/// Which saved desktop a visited desktop is: the saved desktop of this screen that most of the
/// windows matched here by number or title belong to (ties: the one at this position, then the
/// lower), else the saved desktop at this position, if no other visit claimed them first.
/// Pairing by position happens during the visit, as a desktop can't be revisited without a
/// second sweep; so a saved desktop taken only by position (`takenByPosition`) can still be
/// taken by a later visit's votes.
public func claimDesktop(screenID: String, position: Int, strongMatches: [DesktopKey], unclaimed: Set<DesktopKey>,
                         takenByPosition: Set<DesktopKey> = []) -> DesktopKey? {
    var votes: [DesktopKey: Int] = [:]
    for key in strongMatches where key.screenID == screenID && (unclaimed.contains(key) || takenByPosition.contains(key)) {
        votes[key, default: 0] += 1
    }
    let best = votes.max { a, b in
        if a.value != b.value { return a.value < b.value }
        if (a.key.number == position) != (b.key.number == position) { return b.key.number == position }
        return a.key > b.key
    }
    if let best { return best.key }
    let here = DesktopKey(screenID: screenID, number: position)
    return unclaimed.contains(here) ? here : nil
}

/// What to do on one visited desktop of a restore across desktops.
public struct DesktopVisitPlan: Equatable, Sendable {
    /// The saved desktop this desktop was taken to be.
    public let claimed: DesktopKey?
    /// Taken by the windows found here, not only by position.
    public let byVotes: Bool
    public let moves: [PlannedMove]
    /// Saved indices of the windows moved.
    public let placed: [Int]
    /// Saved indices of moved windows found on another desktop or screen than when saved.
    public let elsewhere: [Int]
    /// Saved indices of matched windows parked in Stage Manager's strip: not moved.
    public let inStrip: [Int]

    public init(claimed: DesktopKey?, byVotes: Bool = false, moves: [PlannedMove], placed: [Int], elsewhere: [Int], inStrip: [Int]) {
        self.claimed = claimed
        self.byVotes = byVotes
        self.moves = moves
        self.placed = placed
        self.elsewhere = elsewhere
        self.inStrip = inStrip
    }
}

/// Plans one visited desktop (spec "Restore"): match the windows here by number and title against
/// every saved window not yet placed and claim a saved desktop by them; then keep the matches by
/// number, match that desktop's own windows by title and index order, and the rest by title only. Windows are placed on the screen they're on: a window found on another
/// connected screen than its saved one gets the same relative place there. `liveScreenIDs` maps
/// a live window's id to the screen it is on now.
public func planDesktopVisit(layout: SavedLayout, screenID: String, position: Int, screens: [ScreenInfo], live: [LiveWindow],
                             liveScreenIDs: [Int: String], parked: Set<Int>, alreadyPlaced: Set<Int>,
                             unclaimed: Set<DesktopKey>, takenByPosition: Set<DesktopKey> = [],
                             existingNumbers: [Int: String]) -> DesktopVisitPlan {
    let remaining = Set(layout.windows.indices).subtracting(alreadyPlaced)
    let strong = matchWindows(saved: layout.windows, live: live, existingNumbers: existingNumbers,
                              considered: remaining, indexOrderOnly: [])
    let votes = strong.matches.compactMap { layout.windows[$0.savedIndex].desktopKey }
    let claimed = claimDesktop(screenID: screenID, position: position, strongMatches: votes, unclaimed: unclaimed,
                               takenByPosition: takenByPosition)
    // The claim had votes exactly when a window found here voted for it.
    let byVotes = claimed.map(votes.contains) ?? false
    let liveByID = Dictionary(live.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    // A window found by its number is the same window, wherever it was saved.
    let byNumber = strong.matches.filter { match in
        layout.windows[match.savedIndex].windowNumber.map { liveByID[match.liveID]?.windowNumber == $0 } ?? false
    }
    // Then this desktop's own saved windows, by title and then index order; then the rest, by title
    // only, among the windows still unmatched: a title shared with a window saved on another desktop
    // ("New Tab") mustn't take one of this desktop's windows.
    let ownWindows: Set<Int> = claimed.map { key in remaining.filter { layout.windows[$0].desktopKey == key } } ?? []
    var usedLive = Set(byNumber.map(\.liveID))
    let numbered = Set(byNumber.map(\.savedIndex))
    let own = matchWindows(saved: layout.windows, live: live.filter { !usedLive.contains($0.id) }, existingNumbers: existingNumbers,
                           considered: ownWindows.subtracting(numbered))
    usedLive.formUnion(own.matches.map(\.liveID))
    let others = matchWindows(saved: layout.windows, live: live.filter { !usedLive.contains($0.id) }, existingNumbers: existingNumbers,
                              considered: remaining.subtracting(ownWindows).subtracting(numbered), indexOrderOnly: [])
    let matches = (byNumber + own.matches + others.matches).sorted { $0.savedIndex < $1.savedIndex }

    let connected = Set(screens.map(\.id))
    var moves: [PlannedMove] = []
    var placed: [Int] = []
    var elsewhere: [Int] = []
    var inStrip: [Int] = []
    for match in matches {
        guard !parked.contains(match.liveID) else {
            inStrip.append(match.savedIndex)
            continue
        }
        let saved = layout.windows[match.savedIndex]
        let liveScreen = liveScreenIDs[match.liveID].flatMap { connected.contains($0) ? $0 : nil }
        let target = liveScreen ?? saved.screenID
        guard let frame = restoreFrame(relative: saved.relativeFrame, savedScreenID: target, screens: screens) else { continue }
        let liveMinimized = liveByID[match.liveID]?.isMinimized ?? false
        moves.append(PlannedMove(liveID: match.liveID, frame: frame, unminimize: !saved.isMinimized && liveMinimized))
        placed.append(match.savedIndex)
        // A window saved with no desktop in a layout saved from all desktops was on every desktop.
        let otherDesktop = saved.desktopKey.map { $0 != claimed } ?? false
        if otherDesktop || target != saved.screenID {
            elsewhere.append(match.savedIndex)
        }
    }
    return DesktopVisitPlan(claimed: claimed, byVotes: byVotes, moves: moves, placed: placed, elsewhere: elsewhere, inStrip: inStrip)
}
