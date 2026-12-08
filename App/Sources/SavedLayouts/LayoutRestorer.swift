import AppKit
import ArrangeCore
import os

private let log = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "Restore")

/// Restores a saved layout (spec §5.5). Never closes or quits anything.
///
/// - Stage Manager off: a full switch. Missing apps open, every window goes back, and the
///   other apps with windows showing are hidden.
/// - Stage Manager on: the layout becomes the stage. Its windows are brought out of the strip
///   onto one stage and put back in place; everything else stays in the strip, nothing hidden.
@MainActor
final class LayoutRestorer {
    private(set) var isRestoring = false

    /// The layout apps' windows as they are now. `live[i]` describes `axWindows[i]`.
    private struct Snapshot {
        var axWindows: [AXWindow] = []
        var live: [LiveWindow] = []
        /// Ids of live windows that are on this desktop but not showing (Stage Manager's strip).
        var parked: Set<Int> = []
        var onScreen: [OnScreenWindow] = []
    }

    /// Nil if a restore is already running.
    func restore(_ layout: SavedLayout) async -> RestorePlan? {
        guard !isRestoring else { return nil }
        isRestoring = true
        defer { isRestoring = false }
        let stageManager = StageManager.isOn
        let layoutBundles = Set(layout.windows.map(\.bundleID))

        // 1. Open the apps that aren't running, all at once, each with its own 10 s wait.
        let toLaunch = appsToLaunch(layout, running: WindowInventory.runningApps())
        var failures = await openAll(toLaunch)

        // 2. Unhide the layout's hidden apps, and give their windows a moment to come back.
        let hidden = NSWorkspace.shared.runningApplications.filter {
            $0.isHidden && ($0.bundleIdentifier.map(layoutBundles.contains) ?? false)
        }
        if !hidden.isEmpty {
            hidden.forEach { $0.unhide() }
            try? await Task.sleep(for: .milliseconds(500))
        }

        // 3. Gather the layout apps' windows here. Apps still running with no window anywhere
        //    (their last window was closed) are asked for a new one, then gathered again.
        var snapshot = gather(layoutBundles, stageManager: stageManager)
        let toReopen = appsToReopen(layout, running: WindowInventory.runningApps(), live: snapshot.live,
                                    withWindowsElsewhere: WindowInventory.bundlesWithWindowsElsewhere())
        if !toReopen.isEmpty {
            failures.merge(await openAll(toReopen)) { first, _ in first }
            snapshot = gather(layoutBundles, stageManager: stageManager)
        }

        // 4. Plan. With Stage Manager on, first bring parked layout windows onto the stage,
        //    then look again: on stage, every window can be identified exactly.
        var plan = makePlan(layout, snapshot, failures: failures, stageManager: stageManager, parked: [])
        if stageManager {
            if await buildStage(layout, layoutBundles, failures: failures) {
                snapshot = gather(layoutBundles, stageManager: stageManager)
            }
            // Windows still in the strip can't be placed; they are reported instead.
            plan = makePlan(layout, snapshot, failures: failures, stageManager: stageManager, parked: snapshot.parked)
        }

        // 5. Move, one window at a time, letting other work run in between.
        let screens = ScreenReader.currentScreens()
        for move in plan.moves {
            let window = snapshot.axWindows[move.liveID]
            if move.unminimize {
                window.setMinimized(false)
                try? await Task.sleep(for: .milliseconds(300))   // let the Dock animation finish
            }
            let centre = CGPoint(x: move.frame.midX, y: move.frame.midY)
            let bounds = (screenContaining(centre, in: screens) ?? screens.first)?.visibleFrame ?? move.frame
            WindowMover.move(window, to: move.frame, within: bounds)
            await Task.yield()
        }

        // Check where the windows ended up: some apps refuse a size or position.
        let missed = plan.moves.filter { move in
            guard let frame = snapshot.axWindows[move.liveID].frame else { return true }
            return abs(frame.minX - move.frame.minX) > 2 || abs(frame.minY - move.frame.minY) > 2
                || abs(frame.width - move.frame.width) > 2 || abs(frame.height - move.frame.height) > 2
        }
        if !missed.isEmpty {
            log.notice("Restore: \(missed.count) of \(plan.moves.count) windows are not exactly where the layout puts them")
        }

        // 6. Hide the other apps (never with Stage Manager on: the plan's hide list is empty).
        for pid in plan.hide {
            NSRunningApplication(processIdentifier: pid)?.hide()
        }

        log.notice("Restored a layout: stageManager=\(stageManager) \(plan.moves.count) moved, \(plan.hide.count) apps hidden, \(plan.skipped.count) apps skipped, \(toLaunch.count) opened, \(toReopen.count) asked for a window")
        return plan
    }

    private func makePlan(_ layout: SavedLayout, _ snapshot: Snapshot, failures: [String: LaunchFailure], stageManager: Bool, parked: Set<Int>) -> RestorePlan {
        let apps = WindowInventory.runningApps()
        let visible = stageManager
            ? []
            : appsWithVisibleWindows(snapshot.onScreen, apps: apps, selfPID: ProcessInfo.processInfo.processIdentifier)
        return planRestore(layout: layout, screens: ScreenReader.currentScreens(), apps: apps, live: snapshot.live,
                           visibleAppPIDs: visible, launchFailures: failures, parked: parked)
    }

    /// The layout apps' windows on this desktop. Accessibility lists only the current
    /// desktop's windows. With Stage Manager off, a window must also be showing (or minimised);
    /// with it on, windows parked in the strip count too, and are marked as parked.
    private func gather(_ layoutBundles: Set<String>, stageManager: Bool) -> Snapshot {
        var snapshot = Snapshot(onScreen: WindowInventory.onScreenWindows())
        for app in NSWorkspace.shared.runningApplications {
            guard let bundleID = app.bundleIdentifier, layoutBundles.contains(bundleID) else { continue }
            let pid = app.processIdentifier
            let readable = AXWindow.windows(ofPID: pid).enumerated().compactMap { index, window -> (index: Int, window: AXWindow, frame: CGRect, minimized: Bool)? in
                guard !window.isFullScreen, let frame = window.frame else { return nil }
                return (index, window, frame, window.isMinimized)
            }
            let links = linkWindows(readable.map { ($0.frame, $0.minimized) }, pid: pid, onScreen: snapshot.onScreen)
            for (item, link) in zip(readable, links) where link.isShowing || stageManager {
                let id = snapshot.axWindows.count
                if !link.isShowing { snapshot.parked.insert(id) }
                snapshot.live.append(LiveWindow(id: id, bundleID: bundleID, title: item.window.title, indexInApp: item.index,
                                                isMinimized: item.minimized, windowNumber: link.number))
                snapshot.axWindows.append(item.window)
            }
        }
        return snapshot
    }

    /// Makes the stage hold the layout's windows, by clicking Stage Manager's strip like a person:
    /// if none is on a stage yet, the set holding most of them is clicked (it comes back whole,
    /// replacing the stage); then each app with windows still parked gets its entry Shift-clicked,
    /// which adds one window per click. Every click is checked by looking again. Clicking stops
    /// for good if the pointer moves under it. True if the stage changed.
    private func buildStage(_ layout: SavedLayout, _ layoutBundles: Set<String>, failures: [String: LaunchFailure]) async -> Bool {
        let savedNumbers = Set(layout.windows.compactMap(\.windowNumber))
        // The planned windows that are parked, per pid, in layout order.
        func parkedWanted() -> (snapshot: Snapshot, byPID: [(pid: Int32, parked: Int, showing: Int)], showingFrames: [CGRect]) {
            let snapshot = gather(layoutBundles, stageManager: true)
            let plan = makePlan(layout, snapshot, failures: failures, stageManager: true, parked: [])
            var byPID: [(pid: Int32, parked: Int, showing: Int)] = []
            let showingFrames = plan.moves.filter { !snapshot.parked.contains($0.liveID) && !$0.unminimize }
                .compactMap { snapshot.axWindows[$0.liveID].frame }
            for move in plan.moves {
                guard let pid = pid(of: snapshot.live[move.liveID].bundleID) else { continue }
                let isParked = snapshot.parked.contains(move.liveID)
                if let i = byPID.firstIndex(where: { $0.pid == pid }) {
                    if isParked { byPID[i].parked += 1 } else { byPID[i].showing += 1 }
                } else {
                    byPID.append((pid, isParked ? 1 : 0, isParked ? 0 : 1))
                }
            }
            return (snapshot, byPID, showingFrames)
        }
        func showingCount(_ pid: Int32) -> Int {
            parkedWanted().byPID.first { $0.pid == pid }?.showing ?? 0
        }
        func waitFor(_ condition: () -> Bool) async -> Bool {
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(200))
                if condition() { return true }
            }
            return false
        }

        var state = parkedWanted()
        guard state.byPID.contains(where: { $0.parked > 0 }) else { return false }
        let layoutPIDs = Set(state.byPID.map(\.pid))
        var changed = false

        // 1. No layout window on the stage of the display whose strip holds the layout's set:
        //    bring that set back (each display has its own stage and strip).
        let screens = ScreenReader.currentScreens()
        let entries = StageManager.stripEntries()
        let setIndex = setEntryToBringBack(entries: StageManager.plannable(entries), savedNumbers: savedNumbers, layoutPIDs: layoutPIDs)
        let setDisplay = setIndex.flatMap { StageManager.display(of: entries[$0], in: screens) }
        let onThatStage = state.showingFrames.contains { frame in
            setDisplay.map { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) } ?? true
        }
        if !onThatStage {
            if let index = setIndex {
                let outcome = await StageManager.click(entries[index], shift: false)
                log.notice("Stage Manager: clicked the layout's set: \(String(describing: outcome), privacy: .public)")
                if outcome == .pointerMoved || outcome == .wrongTarget { return false }
                if outcome == .clicked, await waitFor({ parkedWanted().byPID.contains { $0.showing > 0 } }) {
                    changed = true
                }
            }
            if !changed, state.showingFrames.isEmpty,
               let first = state.byPID.first(where: { $0.parked > 0 }), let app = NSRunningApplication(processIdentifier: first.pid) {
                // No entry, or the click didn't take: activating the app also makes its set the stage.
                app.activate()
                changed = await waitFor({ parkedWanted().byPID.contains { $0.showing > 0 } })
                log.notice("Stage Manager: activated the first layout app: \(changed ? "on stage" : "no change", privacy: .public)")
            }
            state = parkedWanted()
        }

        // 2. Add the windows still parked, one Shift-click at a time.
        var givenUp: Set<Int32> = []
        var clicks = 0
        while clicks < 12, let next = state.byPID.first(where: { $0.parked > 0 && !givenUp.contains($0.pid) }) {
            var entries = StageManager.stripEntries()
            var index = entryToAdd(pid: next.pid, entries: StageManager.plannable(entries), savedNumbers: savedNumbers)
            if index == nil, next.showing == 0 {
                // A parked window outside any set gets an entry of its own when raised. (With the
                // app already on stage, raising would replace the stage instead, so not then.)
                if let id = state.snapshot.parked.first(where: { pid(of: state.snapshot.live[$0].bundleID) == next.pid }) {
                    AXUIElementPerformAction(state.snapshot.axWindows[id].element, kAXRaiseAction as CFString)
                    try? await Task.sleep(for: .milliseconds(600))
                    entries = StageManager.stripEntries()
                    index = entryToAdd(pid: next.pid, entries: StageManager.plannable(entries), savedNumbers: savedNumbers)
                }
            }
            guard let index else {
                log.notice("Stage Manager: no strip entry is fronted by a parked layout app; leaving it")
                givenUp.insert(next.pid)
                continue
            }
            let before = next.showing
            let outcome = await StageManager.click(entries[index], shift: true)
            clicks += 1
            log.notice("Stage Manager: Shift-clicked an entry: \(String(describing: outcome), privacy: .public)")
            if outcome == .pointerMoved || outcome == .wrongTarget { break }
            if outcome == .clicked, await waitFor({ showingCount(next.pid) > before }) {
                changed = true
            } else {
                givenUp.insert(next.pid)
            }
            state = parkedWanted()
        }
        return changed
    }

    private func pid(of bundleID: String) -> Int32? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier
    }

    private func openAll(_ bundleIDs: [String]) async -> [String: LaunchFailure] {
        await withTaskGroup(of: (String, LaunchFailure?).self) { group in
            for bundleID in bundleIDs {
                group.addTask { await Self.open(bundleID) }
            }
            var failures: [String: LaunchFailure] = [:]
            for await (bundleID, failure) in group {
                if let failure { failures[bundleID] = failure }
            }
            return failures
        }
    }

    /// Opens an app without bringing it forward (for a running app, this asks it to reopen,
    /// which normally gives a new window) and waits up to 10 s for a window, then a moment
    /// more so apps that reopen several windows can finish.
    private static func open(_ bundleID: String) async -> (String, LaunchFailure?) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return (bundleID, .notInstalled)
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        let pid: pid_t
        do {
            pid = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration).processIdentifier
        } catch {
            log.error("Opening \(bundleID, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            return (bundleID, .noWindow)
        }
        let deadline = ContinuousClock.now + .seconds(10)
        while ContinuousClock.now < deadline {
            if !AXWindow.windows(ofPID: pid).isEmpty {
                try? await Task.sleep(for: .seconds(1))
                return (bundleID, nil)
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return (bundleID, .noWindow)
    }
}
