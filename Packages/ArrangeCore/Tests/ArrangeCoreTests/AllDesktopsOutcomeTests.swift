import CoreGraphics
import Foundation
import Testing
import ArrangeCore

private func outcome(placed: Int, desktops: Int, elsewhereApps: [String] = [], skipped: [SkippedApp] = [],
                     missing: [DesktopKey] = [], stopped: SweepStop? = nil) -> AllDesktopsOutcome {
    AllDesktopsOutcome(placed: placed, desktops: desktops, elsewhereApps: elsewhereApps, skipped: skipped, missing: missing, stopped: stopped)
}

@Test func fullSuccessSaysNothing() {
    #expect(allDesktopsSummary(outcome(placed: 14, desktops: 3), layoutName: "CK1", screenNames: [:]) == nil)
}

@Test func theNoticeNamesEverythingThatHappened() {
    let text = allDesktopsSummary(outcome(placed: 14, desktops: 3, elsewhereApps: ["Chrome", "Chrome"],
                                          skipped: [SkippedApp(appName: "Slack", reason: .notInstalled),
                                                    SkippedApp(appName: "Muse", reason: .onAnotherDesktop(1))],
                                          missing: [DesktopKey(screenID: "dell", number: 4)]),
                                  layoutName: "CK1", screenNames: ["dell": "DELL U4323QE"])
    #expect(text == "Restored CK1: 14 windows on 3 desktops, 1 skipped (Slack isn't installed). 1 window wasn't on any desktop it visited (Muse). 2 were on another desktop or screen than when saved (Chrome), and were arranged where they are. Desktop 4 of DELL U4323QE isn't there any more")
}

@Test func oneOfEachIsSingular() {
    let text = allDesktopsSummary(outcome(placed: 1, desktops: 1, elsewhereApps: ["Notes"]), layoutName: "CK1", screenNames: [:])
    #expect(text == "Restored CK1: 1 window on 1 desktop. 1 was on another desktop or screen than when saved (Notes), and was arranged where it is")
}

@Test func aStoppedSweepSaysSoAndHidesNothing() {
    #expect(appsToHideAfterSweep(visibleOnCoveredDesktops: [1, 2], layoutPIDs: [1], stopped: .userTookOver) == [])
    #expect(appsToHideAfterSweep(visibleOnCoveredDesktops: [1, 2], layoutPIDs: [1], stopped: nil) == [2])
    #expect(allDesktopsSummary(outcome(placed: 5, desktops: 2, stopped: .userTookOver), layoutName: "CK1", screenNames: [:])
            == "Restored CK1: 5 windows on 2 desktops. Stopped because the mouse or keyboard was used, so some desktops weren't arranged")
    #expect(allDesktopsSummary(outcome(placed: 5, desktops: 2, stopped: .didNotLand), layoutName: "CK1", screenNames: [:])
            == "Restored CK1: 5 windows on 2 desktops. Stopped because a desktop switch didn't go as expected, so some desktops weren't arranged")
}

@Test func aSavedDesktopThatIsGoneIsReported() {
    func window(_ screen: String, _ desktop: Int) -> SavedWindow {
        SavedWindow(bundleID: "b", appName: "B", title: "t", indexInApp: 0, screenID: screen, relativeFrame: .zero,
                    absoluteFrame: .zero, isMinimized: false, desktop: desktop)
    }
    let layout = SavedLayout(id: UUID(), name: "All", createdAt: Date(), screens: [],
                             windows: [window("dell", 2), window("dell", 4), window("mbp", 2)],
                             desktops: [SavedScreenDesktops(screenID: "dell", count: 4, reached: [1, 2, 3, 4]),
                                        SavedScreenDesktops(screenID: "mbp", count: 2, reached: [1, 2])])
    // The 43" now has 3 desktops. Desktop 2's window turned up, desktop 4's didn't; desktops 1 and
    // 3 were empty; the laptop isn't connected.
    #expect(goneDesktops(layout: layout, found: [0], connected: ["dell"], counts: ["dell": 3])
            == [DesktopKey(screenID: "dell", number: 4)])
}

@Test func aStoppedSweepDoesNotListWindowsOnDesktopsItDidNotReach() {   // live 8 Dec: 16 windows listed after a nudge
    let text = allDesktopsSummary(outcome(placed: 6, desktops: 1,
                                          skipped: [SkippedApp(appName: "Muse", reason: .onAnotherDesktop(1)),
                                                    SkippedApp(appName: "Chrome", reason: .windowsNotFound(2)),
                                                    SkippedApp(appName: "Slack", reason: .notInstalled)],
                                          stopped: .userTookOver),
                                  layoutName: "E2E All", screenNames: [:])
    #expect(text == "Restored E2E All: 6 windows on 1 desktop, 1 skipped (Slack isn't installed). Stopped because the mouse or keyboard was used, so some desktops weren't arranged")
}

@Test func stoppedBeforePlacingAnythingSaysSoPlainly() {
    #expect(allDesktopsSummary(outcome(placed: 0, desktops: 0, stopped: .userTookOver), layoutName: "E2E All", screenNames: [:])
            == "Didn't restore E2E All. Stopped because the mouse or keyboard was used, so some desktops weren't arranged")
}
