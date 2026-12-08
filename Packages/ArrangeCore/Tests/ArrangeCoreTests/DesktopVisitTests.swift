import CoreGraphics
import Foundation
import Testing
import ArrangeCore

private func key(_ screen: String, _ number: Int) -> DesktopKey { DesktopKey(screenID: screen, number: number) }
private let dellDesktops: Set<DesktopKey> = [key("dell", 1), key("dell", 2), key("dell", 3), key("dell", 4)]

private let dell = ScreenInfo(id: "dell", frame: CGRect(x: -1020, y: -2160, width: 3840, height: 2160),
                              visibleFrame: CGRect(x: -1020, y: -2160, width: 3840, height: 2160))
private let mbp = ScreenInfo(id: "mbp", frame: CGRect(x: 0, y: 0, width: 1800, height: 1169),
                             visibleFrame: CGRect(x: 0, y: 39, width: 1800, height: 1130))

private func saved(_ bundle: String, _ title: String, number: Int?, screen: String = "dell", desktop: Int, index: Int = 0,
                   relative: CGRect = CGRect(x: 0, y: 0, width: 0.5, height: 1)) -> SavedWindow {
    SavedWindow(bundleID: bundle, appName: bundle, title: title, indexInApp: index, screenID: screen,
                relativeFrame: relative, absoluteFrame: .zero, isMinimized: false, windowNumber: number, desktop: desktop)
}
private func layout(_ windows: [SavedWindow]) -> SavedLayout {
    SavedLayout(id: UUID(), name: "All", createdAt: Date(timeIntervalSince1970: 0), screens: [], windows: windows,
                desktops: [SavedScreenDesktops(screenID: "dell", count: 4, reached: [1, 2, 3, 4])])
}
private func visit(_ layout: SavedLayout, screen: String = "dell", position: Int, live: [LiveWindow], parked: Set<Int> = [],
                   alreadyPlaced: Set<Int> = [], unclaimed: Set<DesktopKey> = dellDesktops, numbers: [Int: String] = [:]) -> DesktopVisitPlan {
    planDesktopVisit(layout: layout, screenID: screen, position: position, screens: [mbp, dell], live: live,
                     liveScreenIDs: Dictionary(uniqueKeysWithValues: live.map { ($0.id, screen) }), parked: parked,
                     alreadyPlaced: alreadyPlaced, unclaimed: unclaimed, existingNumbers: numbers)
}

// MARK: - Claiming

@Test func claimFollowsTheMostMatches() {
    #expect(claimDesktop(screenID: "dell", position: 3, strongMatches: [key("dell", 2), key("dell", 2), key("dell", 4)],
                         unclaimed: dellDesktops) == key("dell", 2))
}

@Test func claimFallsBackToPosition() {
    #expect(claimDesktop(screenID: "dell", position: 1, strongMatches: [], unclaimed: dellDesktops) == key("dell", 1))
    #expect(claimDesktop(screenID: "dell", position: 1, strongMatches: [], unclaimed: [key("dell", 2)]) == nil)
}

@Test func votesForAnotherScreenDontClaim() {   // docking moved the laptop's desktops onto the 43"
    #expect(claimDesktop(screenID: "dell", position: 2, strongMatches: [key("mbp", 1), key("mbp", 1)],
                         unclaimed: dellDesktops.union([key("mbp", 1)])) == key("dell", 2))
}

// MARK: - Planning a visit

@Test func aMovedDesktopIsRecognisedByItsWindows() {   // macOS reorders desktops by recent use
    let saved = layout([saved("com.apple.iCal", "Calendar", number: 117, desktop: 2),
                        saved("muse", "Muse", number: 64217, desktop: 2),
                        saved("com.apple.Terminal", "zsh", number: 900, desktop: 3)])
    let live = [LiveWindow(id: 0, bundleID: "com.apple.iCal", title: "Calendar", indexInApp: 0, isMinimized: false, windowNumber: 117),
                LiveWindow(id: 1, bundleID: "muse", title: "Muse", indexInApp: 0, isMinimized: false, windowNumber: 64217)]
    let plan = visit(saved, position: 3, live: live, numbers: [117: "com.apple.iCal", 64217: "muse", 900: "com.apple.Terminal"])
    #expect(plan.claimed == key("dell", 2))
    #expect(plan.placed == [0, 1])
    #expect(plan.elsewhere == [])
}

@Test func indexOrderStaysWithinTheClaimedDesktop() {
    // Both saved Chrome windows have stale numbers and titles that no longer match. Unrestricted
    // index order would take the first (desktop 3's) for the live window here.
    let saved = layout([saved("com.google.Chrome", "Old three", number: 5, desktop: 3, index: 0),
                        saved("com.google.Chrome", "Old two", number: 6, desktop: 2, index: 1)])
    let live = [LiveWindow(id: 0, bundleID: "com.google.Chrome", title: "Something else", indexInApp: 0, isMinimized: false, windowNumber: 99)]
    let plan = visit(saved, position: 2, live: live)
    #expect(plan.claimed == key("dell", 2))
    #expect(plan.placed == [1])
}

@Test func aWindowFoundOnAnotherScreenStaysThere() {
    let saved = layout([saved("com.apple.Notes", "Notes", number: 42, screen: "mbp", desktop: 1)])
    let live = [LiveWindow(id: 0, bundleID: "com.apple.Notes", title: "Notes", indexInApp: 0, isMinimized: false, windowNumber: 42)]
    let plan = visit(saved, position: 1, live: live, numbers: [42: "com.apple.Notes"])
    #expect(plan.moves == [PlannedMove(liveID: 0, frame: CGRect(x: -1020, y: -2160, width: 1920, height: 2160), unminimize: false)])
    #expect(plan.elsewhere == [0])
}

@Test func parkedMatchesAreReportedNotMoved() {
    let saved = layout([saved("com.apple.iCal", "Calendar", number: 117, desktop: 2)])
    let live = [LiveWindow(id: 0, bundleID: "com.apple.iCal", title: "Calendar", indexInApp: 0, isMinimized: false, windowNumber: 117)]
    let plan = visit(saved, position: 2, live: live, parked: [0], numbers: [117: "com.apple.iCal"])
    #expect(plan.inStrip == [0])
    #expect(plan.moves.isEmpty)
    #expect(plan.placed.isEmpty)
}

@Test func windowsPlacedOnAnEarlierDesktopAreNotMatchedAgain() {   // e.g. a window assigned to all desktops
    let saved = layout([saved("com.apple.Notes", "Notes", number: 42, desktop: 1)])
    let live = [LiveWindow(id: 0, bundleID: "com.apple.Notes", title: "Notes", indexInApp: 0, isMinimized: false, windowNumber: 42)]
    let plan = visit(saved, position: 2, live: live, alreadyPlaced: [0], numbers: [42: "com.apple.Notes"])
    #expect(plan.placed.isEmpty)
    #expect(plan.moves.isEmpty)
}
