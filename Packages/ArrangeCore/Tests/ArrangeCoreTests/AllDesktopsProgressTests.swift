import CoreGraphics
import Foundation
import Testing
import ArrangeCore

// Whole restores across desktops, visit by visit, through the bookkeeping the app uses.
// Scenarios from the final review of the all-desktops branch (8 Dec 2026).

private func key(_ screen: String, _ number: Int) -> DesktopKey { DesktopKey(screenID: screen, number: number) }

private let dell = ScreenInfo(id: "dell", frame: CGRect(x: 0, y: 0, width: 3840, height: 2160),
                              visibleFrame: CGRect(x: 0, y: 0, width: 3840, height: 2160))
private let mbp = ScreenInfo(id: "mbp", frame: CGRect(x: 0, y: 2160, width: 1800, height: 1169),
                             visibleFrame: CGRect(x: 0, y: 2199, width: 1800, height: 1130))

private func saved(_ bundle: String, _ title: String, _ number: Int?, desktop: Int?, screen: String = "dell", index: Int = 0) -> SavedWindow {
    SavedWindow(bundleID: bundle, appName: bundle, title: title, indexInApp: index, screenID: screen,
                relativeFrame: CGRect(x: 0, y: 0, width: 0.5, height: 1), absoluteFrame: .zero, isMinimized: false,
                windowNumber: number, desktop: desktop)
}

/// A live window: app, title, window number, index in its app.
private typealias Live = (bundle: String, title: String, number: Int?, index: Int)

private struct Run {
    let layout: SavedLayout
    var progress: AllDesktopsProgress
    var claims: [DesktopKey?] = []
    var covered: [Bool] = []
    var elsewhere: [String] { progress.elsewhere.map { layout.windows[$0].appName } }
}

private func restore(_ windows: [SavedWindow], desktops: [SavedScreenDesktops], screens: [ScreenInfo] = [dell],
                     visits: [(screen: String, position: Int, live: [Live])]) -> Run {
    let layout = SavedLayout(id: UUID(), name: "All", createdAt: Date(timeIntervalSince1970: 0), screens: [], windows: windows,
                             desktops: desktops)
    var numbers: [Int: String] = [:]
    for visit in visits { for window in visit.live { if let number = window.number { numbers[number] = window.bundle } } }
    var run = Run(layout: layout, progress: AllDesktopsProgress(layout: layout))
    for visit in visits {
        let live = visit.live.enumerated().map { LiveWindow(id: $0.offset, bundleID: $0.element.bundle, title: $0.element.title,
                                                            indexInApp: $0.element.index, isMinimized: false, windowNumber: $0.element.number) }
        let plan = run.progress.plan(layout: layout, screenID: visit.screen, position: visit.position, screens: screens, live: live,
                                     liveScreenIDs: Dictionary(uniqueKeysWithValues: live.map { ($0.id, visit.screen) }), parked: [],
                                     existingNumbers: numbers)
        run.claims.append(plan.claimed)
        run.covered.append(run.progress.covers(plan))
        run.progress.record(plan)
    }
    return run
}

private func dellDesktops(_ count: Int) -> [SavedScreenDesktops] {
    [SavedScreenDesktops(screenID: "dell", count: count, reached: Array(1...count))]
}

/// Review H4b: Chrome restarted, so window numbers are stale and only titles match. Desktop 1's
/// second window now shows "New Tab", the title of a window saved on desktop 3.
@Test func aSameTitleOnAnotherDesktopDoesNotTakeThisDesktopsWindow() {
    let run = restore([saved("chrome", "Inbox - Gmail", nil, desktop: 1, index: 0),
                       saved("chrome", "Calendar - Week", nil, desktop: 1, index: 1),
                       saved("chrome", "Docs - Design", nil, desktop: 3, index: 2),
                       saved("chrome", "New Tab", nil, desktop: 3, index: 3)],
                      desktops: dellDesktops(3),
                      visits: [("dell", 1, [("chrome", "Inbox (3) - Gmail", nil, 0), ("chrome", "New Tab", nil, 1)]),
                               ("dell", 2, []),
                               ("dell", 3, [("chrome", "Docs - Design", nil, 2), ("chrome", "New Tab", nil, 3)])])
    #expect(run.claims == [key("dell", 1), key("dell", 2), key("dell", 3)])
    #expect(run.progress.placed == [0, 1, 2, 3])
    #expect(run.elsewhere.isEmpty)
}

/// Review H1: a window on every desktop (saved with no desktop) after macOS rearranged the desktops.
/// It gives no vote, is placed once and isn't reported.
@Test func aWindowOnEveryDesktopIsPlacedOnceAndNotReported() {
    let everywhere: Live = ("notes", "W", 100, 0)
    let run = restore([saved("notes", "W", 100, desktop: nil),
                       saved("cal", "Calendar", 200, desktop: 2),
                       saved("term", "zsh", 300, desktop: 3),
                       saved("teams", "Teams", 400, desktop: 4)],
                      desktops: dellDesktops(4),
                      visits: [("dell", 1, [everywhere, ("teams", "Teams", 400, 0)]), ("dell", 2, [everywhere, ("cal", "Calendar", 200, 0)]),
                               ("dell", 3, [everywhere, ("term", "zsh", 300, 0)]), ("dell", 4, [everywhere])])
    #expect(run.claims == [key("dell", 4), key("dell", 2), key("dell", 3), nil])
    #expect(run.progress.placed == [0, 1, 2, 3])
    #expect(run.elsewhere.isEmpty)
    #expect(run.progress.missing(layout: run.layout, connected: ["dell"], counts: ["dell": 4]).isEmpty)
}

/// Review H1b: the desktop that held only the window on every desktop isn't reported gone.
@Test func aDesktopWithOnlyAWindowOnEveryDesktopIsNotGone() {
    let everywhere: Live = ("notes", "W", 100, 0)
    let run = restore([saved("notes", "W", 100, desktop: nil),
                       saved("cal", "Calendar", 200, desktop: 2),
                       saved("term", "zsh", 300, desktop: 3), saved("term", "zsh 2", 301, desktop: 3, index: 1),
                       saved("teams", "Teams", 400, desktop: 4)],
                      desktops: dellDesktops(4),
                      visits: [("dell", 1, [everywhere, ("term", "zsh", 300, 0), ("term", "zsh 2", 301, 1)]),
                               ("dell", 2, [everywhere, ("cal", "Calendar", 200, 0)]),
                               ("dell", 3, [everywhere]), ("dell", 4, [everywhere, ("teams", "Teams", 400, 0)])])
    #expect(run.claims == [key("dell", 3), key("dell", 2), nil, key("dell", 4)])
    #expect(run.elsewhere.isEmpty)
    #expect(run.progress.missing(layout: run.layout, connected: ["dell"], counts: ["dell": 4]).isEmpty)
}

/// A window on every desktop whose app isn't running gets its app opened on the first desktop
/// of its screen that the restore takes for a saved one.
@Test func aWindowOnEveryDesktopIsWantedOnItsScreen() {
    let layout = SavedLayout(id: UUID(), name: "All", createdAt: Date(timeIntervalSince1970: 0), screens: [],
                             windows: [saved("notes", "W", 100, desktop: nil), saved("cal", "Calendar", 200, desktop: 2),
                                       saved("term", "zsh", 300, desktop: 3), saved("finder", "Recents", 9, desktop: nil, screen: "mbp")],
                             desktops: dellDesktops(3))
    let progress = AllDesktopsProgress(layout: layout)
    #expect(progress.wanted(layout: layout, claimed: key("dell", 2), screenID: "dell") == [0, 1])
}

/// Review H2: a desktop added since the save (or a full-screen app's space, whose window isn't
/// listed) sits first. It takes saved desktop 1 by position, but the desktop holding desktop 1's
/// windows takes it back by its votes, so nothing shifts; and only desktops recognised by their
/// windows count as covered for hiding.
@Test func aDesktopAddedSinceDoesNotShiftTheOthersOrGetCovered() {
    let run = restore([saved("cal", "Calendar", 200, desktop: 1), saved("term", "zsh", 300, desktop: 2),
                       saved("teams", "Teams", 400, desktop: 3)],
                      desktops: dellDesktops(3),
                      visits: [("dell", 1, []), ("dell", 2, [("cal", "Calendar", 200, 0)]), ("dell", 3, [("term", "zsh", 300, 0)]),
                               ("dell", 4, [("teams", "Teams", 400, 0)])])
    #expect(Array(run.claims.dropFirst()) == [key("dell", 1), key("dell", 2), key("dell", 3)])
    #expect(run.elsewhere.isEmpty)
    #expect(run.covered == [false, true, true, true])
}

/// Review H3: desktop 2's windows were all closed and the desktops rearranged. The screen still has
/// four desktops, so none has gone.
@Test func aDesktopWhoseWindowsWereClosedIsNotGone() {
    let run = restore([saved("x", "X", 10, desktop: 1), saved("cal", "Calendar", 200, desktop: 2),
                       saved("y", "Y", 30, desktop: 3), saved("z", "Z", 40, desktop: 4)],
                      desktops: dellDesktops(4),
                      visits: [("dell", 1, [("y", "Y", 30, 0)]), ("dell", 2, [("x", "X", 10, 0)]), ("dell", 3, []),
                               ("dell", 4, [("z", "Z", 40, 0)])])
    #expect(run.progress.missing(layout: run.layout, connected: ["dell"], counts: ["dell": 4]).isEmpty)
}

/// A desktop removed since: reported if none of its windows turned up, not if they did (they're
/// reported as on another desktop instead).
@Test func aRemovedDesktopIsReportedUnlessItsWindowsTurnedUp() {
    let windows = [saved("a", "A", 1, desktop: 1), saved("b", "B", 2, desktop: 2), saved("c", "C", 3, desktop: 3)]
    let gone = restore(windows, desktops: dellDesktops(3), visits: [("dell", 1, [("a", "A", 1, 0)]), ("dell", 2, [("b", "B", 2, 0)])])
    #expect(gone.progress.missing(layout: gone.layout, connected: ["dell"], counts: ["dell": 2]) == [key("dell", 3)])
    let moved = restore(windows, desktops: dellDesktops(3),
                        visits: [("dell", 1, [("a", "A", 1, 0)]), ("dell", 2, [("b", "B", 2, 0), ("c", "C", 3, 0)])])
    #expect(moved.progress.missing(layout: moved.layout, connected: ["dell"], counts: ["dell": 2]).isEmpty)
    #expect(moved.elsewhere == ["c"])
}

/// Review H5 (Review Focus 3): saved undocked, the laptop's four desktops; now docked, they sit on
/// the 43" after its own desktop, and the laptop has one. The windows found are arranged where they
/// are and reported once; only the desktop none of whose windows turned up is reported gone.
@Test func dockedDesktopsAreReportedOnce() {
    let run = restore([saved("a", "A", 1, desktop: 1, screen: "mbp"), saved("b", "B", 2, desktop: 2, screen: "mbp"),
                       saved("c", "C", 3, desktop: 3, screen: "mbp"), saved("d", "D", nil, desktop: 4, screen: "mbp")],
                      desktops: [SavedScreenDesktops(screenID: "mbp", count: 4, reached: [1, 2, 3, 4])],
                      screens: [mbp, dell],
                      visits: [("dell", 1, []), ("dell", 2, [("a", "A", 1, 0)]), ("dell", 3, [("b", "B", 2, 0)]),
                               ("dell", 4, [("c", "C", 3, 0)]), ("dell", 5, [("d", "Untitled", 99, 0)]), ("mbp", 1, [])])
    #expect(run.elsewhere == ["a", "b", "c"])
    #expect(run.progress.missing(layout: run.layout, connected: ["mbp", "dell"], counts: ["dell": 5, "mbp": 1]) == [key("mbp", 4)])
}

/// Stopped after two of four desktops: the saved desktops with windows it didn't get to, except
/// one whose windows all turned up on a desktop it did visit, and the empty one.
@Test func aStoppedRestoreKnowsWhichSavedDesktopsItDidNotReach() {
    let run = restore([saved("a", "A", 1, desktop: 1), saved("b", "B", 2, desktop: 2), saved("c", "C", 3, desktop: 3),
                       saved("d", "D", 4, desktop: 4)],
                      desktops: dellDesktops(5),
                      visits: [("dell", 1, [("a", "A", 1, 0)]), ("dell", 2, [("b", "B", 2, 0), ("d", "D", 4, 0)])])
    #expect(run.progress.notReached(layout: run.layout, connected: ["dell"]) == [key("dell", 3)])
}

/// Stopped after an empty first desktop that took saved desktop 1 by position only: desktop 1's
/// windows weren't found, so it wasn't reached either.
@Test func aDesktopTakenOnlyByPositionBeforeAStopWasNotReached() {
    let run = restore([saved("a", "A", 1, desktop: 1), saved("b", "B", 2, desktop: 2)],
                      desktops: dellDesktops(3), visits: [("dell", 1, [])])
    #expect(run.claims == [key("dell", 1)])
    #expect(run.progress.notReached(layout: run.layout, connected: ["dell"]) == [key("dell", 1), key("dell", 2)])
}
