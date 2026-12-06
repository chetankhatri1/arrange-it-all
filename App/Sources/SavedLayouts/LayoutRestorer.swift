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
            if await bringOntoStage(plan, snapshot) {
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

    /// Brings the strip sets holding the plan's parked windows onto the stage: the first one
    /// replaces the stage if no layout window is on it yet, the rest are added. The strip is
    /// read again before each step because it changes. True if anything was brought.
    private func bringOntoStage(_ plan: RestorePlan, _ snapshot: Snapshot) async -> Bool {
        let movedIDs = plan.moves.map(\.liveID)
        var apps: [String] = []
        for id in movedIDs where snapshot.parked.contains(id) && !apps.contains(snapshot.live[id].bundleID) {
            apps.append(snapshot.live[id].bundleID)
        }
        guard !apps.isEmpty else { return false }
        log.notice("Stage Manager: \(snapshot.parked.count) layout-app windows parked; bringing \(apps.count) apps onto the stage")
        var replaceStage = !movedIDs.contains { !snapshot.parked.contains($0) && !snapshot.live[$0].isMinimized }
        var brought = false
        for bundleID in apps {
            let titles = snapshot.live.filter { $0.bundleID == bundleID }.map(\.title)
            let entries = StageManager.stripEntries()
            guard let index = stripEntriesToStage(entryTitles: entries.map(\.title), appWindowTitles: [titles]).first else {
                continue   // already on stage with an earlier set, or not in the strip
            }
            if replaceStage {
                log.notice("Stage Manager: bringing strip entry \(index) of \(entries.count) to the stage")
                StageManager.bringToStage(entries[index])
                replaceStage = false
            } else {
                log.notice("Stage Manager: adding strip entry \(index) of \(entries.count) to the stage")
                StageManager.addToStage(entries[index])
            }
            brought = true
            try? await Task.sleep(for: .milliseconds(700))   // Stage Manager animates the change
        }
        if !brought { log.notice("Stage Manager: no strip entry matched the layout's parked windows") }
        return brought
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
