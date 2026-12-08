import CoreGraphics
import Foundation
import Testing
import ArrangeCore

private let laptop = ScreenInfo(id: "mbp", frame: CGRect(x: 0, y: 0, width: 1800, height: 1169), visibleFrame: CGRect(x: 0, y: 39, width: 1800, height: 1130))
private func window(_ bundle: String, _ app: String, _ title: String, x: CGFloat, minimised: Bool = false) -> SavedWindow {
    SavedWindow(bundleID: bundle, appName: app, title: title, indexInApp: 0, screenID: "mbp",
                relativeFrame: CGRect(x: x, y: 0, width: 0.5, height: 1), absoluteFrame: .zero, isMinimized: minimised)
}
private let work = SavedLayout(id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!, name: "Work", createdAt: Date(timeIntervalSince1970: 0),
    screens: [SavedScreen(id: "mbp", frame: laptop.frame, visibleFrame: laptop.visibleFrame)],
    windows: [window("com.google.Chrome", "Google Chrome", "Inbox", x: 0),
              window("com.microsoft.VSCode", "Code", "arrange-it-all", x: 0.5),
              window("com.tinyspeck.slackmacgap", "Slack", "Slack", x: 0)])
private let apps = [
    RunningAppInfo(pid: 100, bundleID: "com.google.Chrome", name: "Google Chrome", isRegular: true, isHidden: false),
    RunningAppInfo(pid: 200, bundleID: "com.microsoft.VSCode", name: "Code", isRegular: true, isHidden: true),
    RunningAppInfo(pid: 300, bundleID: "com.microsoft.teams2", name: "Microsoft Teams", isRegular: true, isHidden: false),
    RunningAppInfo(pid: 500, bundleID: "com.apple.finder", name: "Finder", isRegular: true, isHidden: false),
    RunningAppInfo(pid: 600, bundleID: "com.apple.WindowManager", name: "WindowManager", isRegular: false, isHidden: false),
    RunningAppInfo(pid: 999, bundleID: "io.github.chetankhatri1.ArrangeItAll", name: "Arrange It All", isRegular: false, isHidden: false),
]

@Test func appsToLaunchAreTheMissingOnesOnce() {
    #expect(appsToLaunch(work, running: apps) == ["com.tinyspeck.slackmacgap"])
}

@Test func visibleAppsIgnoreSelfNonRegularTinyAndOtherLayers() {
    let big = CGRect(x: 0, y: 39, width: 900, height: 1130)
    let windows = [
        OnScreenWindow(pid: 100, layer: 0, bounds: big, alpha: 1, number: 0),
        OnScreenWindow(pid: 999, layer: 0, bounds: big, alpha: 1, number: 0),
        OnScreenWindow(pid: 600, layer: 0, bounds: big, alpha: 1, number: 0),
        OnScreenWindow(pid: 400, layer: 25, bounds: CGRect(x: 593, y: 0, width: 614, height: 56), alpha: 1, number: 0),
        OnScreenWindow(pid: 300, layer: 0, bounds: CGRect(x: 0, y: 0, width: 40, height: 40), alpha: 1, number: 0),
        OnScreenWindow(pid: 500, layer: 0, bounds: big, alpha: 0, number: 0),
    ]
    #expect(appsWithVisibleWindows(windows, apps: apps, selfPID: 999) == [100])
}

@Test func planRestoreCoversMoveUnminimiseUnhideHideAndSkip() {
    let live = [LiveWindow(id: 1, bundleID: "com.google.Chrome", title: "Inbox", indexInApp: 0, isMinimized: true),
                LiveWindow(id: 2, bundleID: "com.microsoft.VSCode", title: "arrange-it-all", indexInApp: 0, isMinimized: false)]
    let plan = planRestore(layout: work, screens: [laptop], apps: apps, live: live, visibleAppPIDs: [100, 300, 500],
                           launchFailures: ["com.tinyspeck.slackmacgap": .notInstalled])
    #expect(plan == RestorePlan(
        moves: [PlannedMove(liveID: 1, frame: CGRect(x: 0, y: 39, width: 900, height: 1130), unminimize: true),
                PlannedMove(liveID: 2, frame: CGRect(x: 900, y: 39, width: 900, height: 1130), unminimize: false)],
        unhide: [200], hide: [300, 500],
        skipped: [SkippedApp(appName: "Slack", reason: .notInstalled)]))
    #expect(restoreSummary(plan, layoutName: "Work") == "Restored Work: 2 windows, 1 skipped (Slack isn't installed)")
}

@Test func summaryNamesEachKindOfSkip() {
    let plan = RestorePlan(moves: [PlannedMove(liveID: 1, frame: .zero, unminimize: false)], unhide: [], hide: [],
                           skipped: [SkippedApp(appName: "Notes", reason: .noWindow), SkippedApp(appName: "Google Chrome", reason: .windowsNotFound(2))])
    #expect(restoreSummary(plan, layoutName: "Home") == "Restored Home: 1 window, 2 skipped (Notes didn't open a window; Google Chrome: 2 windows not found, maybe on another desktop)")
}

@Test func fullSuccessIsSilent() {
    #expect(restoreSummary(RestorePlan(moves: [PlannedMove(liveID: 1, frame: .zero, unminimize: false)], unhide: [], hide: [], skipped: []), layoutName: "Work") == nil)
}

@Test func nothingPlacedMeansNothingHidden() {   // e.g. restoring from a desktop the layout's windows aren't on
    let plan = planRestore(layout: work, screens: [laptop], apps: apps, live: [], visibleAppPIDs: [100, 300, 500],
                           launchFailures: ["com.tinyspeck.slackmacgap": .notInstalled])
    #expect(plan.moves.isEmpty)
    #expect(plan.hide.isEmpty)
}

@Test func runningAppWithNoWindowsHereIsReopened() {   // VS Code's last window was closed, the app still runs
    let live = [LiveWindow(id: 1, bundleID: "com.google.Chrome", title: "Inbox", indexInApp: 0, isMinimized: false)]
    #expect(appsToReopen(work, running: apps, live: live, withWindowsElsewhere: []) == ["com.microsoft.VSCode"])
}

@Test func appWithWindowsOnAnotherDesktopIsNotReopened() {
    #expect(appsToReopen(work, running: apps, live: [], withWindowsElsewhere: ["com.microsoft.VSCode"]) == ["com.google.Chrome"])
}

@Test func windowsLeftInTheStripAreReportedNotPlaced() {
    let live = [LiveWindow(id: 1, bundleID: "com.google.Chrome", title: "Inbox", indexInApp: 0, isMinimized: false),
                LiveWindow(id: 2, bundleID: "com.microsoft.VSCode", title: "arrange-it-all", indexInApp: 0, isMinimized: false)]
    let plan = planRestore(layout: work, screens: [laptop], apps: apps, live: live, visibleAppPIDs: [],
                           launchFailures: ["com.tinyspeck.slackmacgap": .notInstalled], parked: [1])
    #expect(plan.moves.map(\.liveID) == [2])
    #expect(plan.skipped == [SkippedApp(appName: "Google Chrome", reason: .stillInStrip(1)), SkippedApp(appName: "Slack", reason: .notInstalled)])
    #expect(restoreSummary(plan, layoutName: "Work") == "Restored Work: 1 window, 2 skipped (Google Chrome: 1 window left in Stage Manager's strip, Shift-click it to add it; Slack isn't installed)")
}
