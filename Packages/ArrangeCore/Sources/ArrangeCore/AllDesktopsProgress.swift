/// The bookkeeping of a restore across desktops, visit by visit (spec "Restore"): which saved
/// desktop each visited desktop was taken to be, and what has been placed so far.
public struct AllDesktopsProgress: Sendable {
    /// Saved indices of the windows placed.
    public private(set) var placed = Set<Int>()
    /// Saved indices of windows placed on another desktop or screen than when saved.
    public private(set) var elsewhere: [Int] = []
    /// Saved indices of windows found parked in Stage Manager's strip and left there.
    public private(set) var leftInStrip = Set<Int>()
    /// Visited desktops where at least one window was placed.
    public private(set) var desktopsArranged = 0
    /// Saved desktops some visited desktop was taken to be.
    public private(set) var claimed = Set<DesktopKey>()
    private var unclaimed: Set<DesktopKey>
    /// Claimed only by position, so a later visit's votes can still take them.
    private var heldByPosition = Set<DesktopKey>()
    /// Claimed by the windows found on a visited desktop.
    private var recognised = Set<DesktopKey>()
    private let reached: [String: Set<Int>]

    public init(layout: SavedLayout) {
        var keys = Set(layout.windows.compactMap(\.desktopKey))
        for screen in layout.desktops ?? [] where screen.count > 0 {
            for number in 1...screen.count { keys.insert(DesktopKey(screenID: screen.screenID, number: number)) }
        }
        unclaimed = keys
        reached = Dictionary((layout.desktops ?? []).map { ($0.screenID, Set($0.reached)) }, uniquingKeysWith: { first, _ in first })
    }

    /// Plans the desktop being visited. `layout` is the restore's layout, with stale window numbers
    /// dropped (it can change mid-restore as apps open; its windows keep their indices).
    public func plan(layout: SavedLayout, screenID: String, position: Int, screens: [ScreenInfo], live: [LiveWindow],
                     liveScreenIDs: [Int: String], parked: Set<Int>, existingNumbers: [Int: String]) -> DesktopVisitPlan {
        planDesktopVisit(layout: layout, screenID: screenID, position: position, screens: screens, live: live,
                         liveScreenIDs: liveScreenIDs, parked: parked, alreadyPlaced: placed, unclaimed: unclaimed,
                         takenByPosition: heldByPosition, existingNumbers: existingNumbers)
    }

    /// The saved windows not yet placed that a visit taken to be `claimed` on `screenID` wants:
    /// their apps are opened there if they have no window. Windows on every desktop of this
    /// screen are wanted on each.
    public func wanted(layout: SavedLayout, claimed: DesktopKey, screenID: String) -> [Int] {
        layout.windows.indices.filter { index in
            let window = layout.windows[index]
            return !placed.contains(index) && (window.desktopKey == claimed || (window.desktop == nil && window.screenID == screenID))
        }
    }

    /// Records a visit once its moves are made.
    public mutating func record(_ visit: DesktopVisitPlan) {
        placed.formUnion(visit.placed)
        elsewhere += visit.elsewhere
        leftInStrip.formUnion(visit.inStrip)
        if !visit.moves.isEmpty { desktopsArranged += 1 }
        if let key = visit.claimed {
            unclaimed.remove(key)
            claimed.insert(key)
            if visit.byVotes {
                heldByPosition.remove(key)
                recognised.insert(key)
            } else {
                heldByPosition.insert(key)
            }
        }
    }

    /// Whether the layout covers the visited desktop, so that with Stage Manager off the other
    /// apps showing on it are hidden after a full sweep: it was recognised by its windows as a
    /// saved desktop the save reached. A desktop taken only by position may be one added since,
    /// or a full-screen app's space, and is left alone.
    public func covers(_ visit: DesktopVisitPlan) -> Bool {
        guard visit.byVotes, let key = visit.claimed else { return false }
        return reached[key.screenID]?.contains(key.number) == true
    }

    /// After a stopped sweep: saved desktops of connected screens with windows that no visited
    /// desktop was recognised as (by its windows) and whose windows didn't all turn up elsewhere.
    public func notReached(layout: SavedLayout, connected: Set<String>) -> [DesktopKey] {
        let found = placed.union(leftInStrip)
        let windowsByDesktop = Dictionary(grouping: layout.windows.indices.compactMap { index in
            layout.windows[index].desktopKey.map { (key: $0, index: index) }
        }, by: \.key)
        return windowsByDesktop.compactMap { key, windows -> DesktopKey? in
            guard connected.contains(key.screenID), !recognised.contains(key),
                  !windows.allSatisfy({ found.contains($0.index) }) else { return nil }
            return key
        }
        .sorted()
    }

    /// After a full sweep: saved desktops of connected screens that have gone. `counts`: how many
    /// desktops the sweep found on each screen.
    public func missing(layout: SavedLayout, connected: Set<String>, counts: [String: Int]) -> [DesktopKey] {
        goneDesktops(layout: layout, found: placed.union(leftInStrip), connected: connected, counts: counts)
    }
}
