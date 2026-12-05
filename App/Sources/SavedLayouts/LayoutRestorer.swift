import AppKit
import ArrangeCore
import os

private let log = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "Restore")

/// Restores a saved layout with a full switch (spec §5.5): opens missing apps, puts every
/// window back, then hides the other apps. Never closes or quits anything.
@MainActor
final class LayoutRestorer {
    private(set) var isRestoring = false

    /// Nil if a restore is already running.
    func restore(_ layout: SavedLayout) async -> RestorePlan? {
        guard !isRestoring else { return nil }
        isRestoring = true
        defer { isRestoring = false }
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let layoutBundles = Set(layout.windows.map(\.bundleID))

        // 1. Open the apps that aren't running, all at once, each with its own 10 s wait.
        let toLaunch = appsToLaunch(layout, running: WindowInventory.runningApps())
        let failures = await withTaskGroup(of: (String, LaunchFailure?).self) { group in
            for bundleID in toLaunch {
                group.addTask { await Self.launch(bundleID) }
            }
            var failures: [String: LaunchFailure] = [:]
            for await (bundleID, failure) in group {
                if let failure { failures[bundleID] = failure }
            }
            return failures
        }

        // 2. Unhide the layout's hidden apps, and give their windows a moment to come back.
        let hidden = NSWorkspace.shared.runningApplications.filter {
            $0.isHidden && ($0.bundleIdentifier.map(layoutBundles.contains) ?? false)
        }
        if !hidden.isEmpty {
            hidden.forEach { $0.unhide() }
            try? await Task.sleep(for: .milliseconds(500))
        }

        // 3. Gather the layout apps' windows that are on this desktop (or minimised).
        let onScreen = WindowInventory.onScreenWindows()
        var axWindows: [AXWindow] = []
        var live: [LiveWindow] = []
        for app in NSWorkspace.shared.runningApplications {
            guard let bundleID = app.bundleIdentifier, layoutBundles.contains(bundleID) else { continue }
            for (index, window) in AXWindow.windows(ofPID: app.processIdentifier).enumerated() {
                guard !window.isFullScreen, let frame = window.frame else { continue }
                let minimized = window.isMinimized
                guard WindowInventory.isOnCurrentDesktop(frame, minimized: minimized, pid: app.processIdentifier, onScreen: onScreen) else {
                    continue
                }
                live.append(LiveWindow(id: axWindows.count, bundleID: bundleID, title: window.title, indexInApp: index, isMinimized: minimized))
                axWindows.append(window)
            }
        }

        // 4. Plan.
        let apps = WindowInventory.runningApps()
        let screens = ScreenReader.currentScreens()
        let plan = planRestore(
            layout: layout, screens: screens, apps: apps, live: live,
            visibleAppPIDs: appsWithVisibleWindows(onScreen, apps: apps, selfPID: selfPID),
            launchFailures: failures
        )

        // 5. Move, one window at a time, letting other work run in between.
        for move in plan.moves {
            let window = axWindows[move.liveID]
            if move.unminimize {
                window.setMinimized(false)
                try? await Task.sleep(for: .milliseconds(300))   // let the Dock animation finish
            }
            let centre = CGPoint(x: move.frame.midX, y: move.frame.midY)
            let bounds = (screenContaining(centre, in: screens) ?? screens.first)?.visibleFrame ?? move.frame
            WindowMover.move(window, to: move.frame, within: bounds)
            await Task.yield()
        }

        // 6. Hide the other apps. Hide only: nothing is ever closed or quit.
        for pid in plan.hide {
            NSRunningApplication(processIdentifier: pid)?.hide()
        }

        log.notice("Restored a layout: \(plan.moves.count) moved, \(plan.hide.count) apps hidden, \(plan.skipped.count) apps skipped, \(toLaunch.count) opened")
        return plan
    }

    /// Opens an app without bringing it forward and waits up to 10 s for its first window,
    /// then a moment more so apps that reopen several windows can finish.
    private static func launch(_ bundleID: String) async -> (String, LaunchFailure?) {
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
