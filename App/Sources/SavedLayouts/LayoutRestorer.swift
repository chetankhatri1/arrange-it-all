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
/// - A layout saved from all desktops: the same on every desktop of every screen, stepping
///   through them (`DesktopSweeper`) and returning each screen to where it was.
@MainActor
final class LayoutRestorer {
    enum Result {
        case oneDesktop(RestorePlan)
        case allDesktops(AllDesktopsOutcome)
    }

    private(set) var isRestoring = false

    /// The layout apps' windows as they are now. `live[i]` describes `axWindows[i]`.
    private struct Snapshot {
        var axWindows: [AXWindow] = []
        var live: [LiveWindow] = []
        /// Ids of live windows that are on this desktop but not showing (Stage Manager's strip).
        var parked: Set<Int> = []
        var onScreen: [OnScreenWindow] = []
    }

    /// Nil if a restore or a sweep is already running.
    func restore(_ layout: SavedLayout) async -> Result? {
        guard !isRestoring, !DesktopSweeper.isRunning else { return nil }
        isRestoring = true
        defer { isRestoring = false }
        if layout.windows.contains(where: { $0.desktop != nil }) {
            return .allDesktops(await restoreAllDesktops(layout))
        }
        return .oneDesktop(await restoreThisDesktop(layout))
    }

    private func restoreThisDesktop(_ layout: SavedLayout) async -> RestorePlan {
        let stageManager = StageManager.isOn
        let layoutBundles = Set(layout.windows.map(\.bundleID))

        // 1. Open the apps that aren't running, all at once, each with its own 10 s wait.
        let toLaunch = appsToLaunch(layout, running: WindowInventory.runningApps())
        var failures = await openAll(toLaunch)

        // 2. Unhide the layout's hidden apps, and give their windows a moment to come back.
        await unhideApps(layoutBundles)

        // Apps started since the layout was saved have new window numbers: forget the old ones.
        let layout = withStaleWindowNumbersDropped(layout, launchDates: Self.launchDates())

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
            if await buildStage(layout, layoutBundles, failures: failures).changed {
                snapshot = gather(layoutBundles, stageManager: stageManager)
            }
            // Windows still in the strip can't be placed; they are reported instead.
            plan = makePlan(layout, snapshot, failures: failures, stageManager: stageManager, parked: snapshot.parked)
        }

        // 5. Move, one window at a time, letting other work run in between.
        await perform(plan.moves, snapshot)

        // 6. Hide the other apps (never with Stage Manager on: the plan's hide list is empty).
        for pid in plan.hide {
            NSRunningApplication(processIdentifier: pid)?.hide()
        }

        log.notice("Restored a layout: stageManager=\(stageManager) \(plan.moves.count) moved, \(plan.hide.count) apps hidden, \(plan.skipped.count) apps skipped, \(toLaunch.count) opened, \(toReopen.count) asked for a window")
        return plan
    }

    /// Restores a layout saved from all desktops (design: "Restore"): steps through every desktop
    /// of every screen, and on each one recognises which saved desktop it is, opens the apps it
    /// needs, builds its stage (Stage Manager on) and puts its windows back. Hiding (Stage Manager
    /// off) waits until every desktop has been visited, and doesn't happen if the sweep was stopped.
    private func restoreAllDesktops(_ saved: SavedLayout) async -> AllDesktopsOutcome {
        let stageManager = StageManager.isOn
        let layoutBundles = Set(saved.windows.map(\.bundleID))
        let screens = ScreenReader.currentScreens()
        let selfPID = ProcessInfo.processInfo.processIdentifier
        await unhideApps(layoutBundles)

        var layout = withStaleWindowNumbersDropped(saved, launchDates: Self.launchDates())
        let reached = Dictionary((layout.desktops ?? []).map { ($0.screenID, Set($0.reached)) }, uniquingKeysWith: { first, _ in first })
        var unclaimed = Set(layout.windows.compactMap(\.desktopKey))
        for screen in layout.desktops ?? [] where screen.count > 0 {
            for number in 1...screen.count { unclaimed.insert(DesktopKey(screenID: screen.screenID, number: number)) }
        }
        var claimed = Set<DesktopKey>()
        var placed = Set<Int>()
        var elsewhere: [Int] = []
        var leftInStrip = Set<Int>()
        var desktopsArranged = 0
        var covered = Set<Int32>()
        var failures: [String: LaunchFailure] = [:]
        var opened = Set<String>()

        let sweep = await DesktopSweeper.sweep(screens: screens) { screen, position in
            @MainActor func planHere(_ snapshot: Snapshot, parked: Set<Int>) -> DesktopVisitPlan {
                planDesktopVisit(layout: layout, screenID: screen.id, position: position, screens: screens, live: snapshot.live,
                                 liveScreenIDs: Dictionary(uniqueKeysWithValues: snapshot.live.map { ($0.id, screen.id) }),
                                 parked: parked, alreadyPlaced: placed, unclaimed: unclaimed,
                                 existingNumbers: WindowInventory.windowOwners())
            }
            var snapshot = gather(layoutBundles, stageManager: stageManager, on: screen)
            var visit = planHere(snapshot, parked: snapshot.parked)

            // Open the apps this desktop's saved windows need: not running, or running with no
            // window anywhere. Each app at most once per restore; it opens on this desktop.
            if let key = visit.claimed {
                let wanted = layout.windows.indices.filter { !placed.contains($0) && layout.windows[$0].desktopKey == key }
                let here = SavedLayout(id: layout.id, name: layout.name, createdAt: layout.createdAt, screens: layout.screens,
                                       windows: wanted.map { layout.windows[$0] })
                let running = WindowInventory.runningApps()
                var toOpen = appsToLaunch(here, running: running)
                if !wanted.isEmpty {
                    toOpen += appsToReopen(here, running: running, live: gather(layoutBundles, stageManager: stageManager).live,
                                           withWindowsElsewhere: WindowInventory.bundlesWithWindowsElsewhere())
                }
                toOpen = toOpen.filter { !opened.contains($0) }
                if !toOpen.isEmpty {
                    opened.formUnion(toOpen)
                    failures.merge(await openAll(toOpen)) { first, _ in first }
                    if DesktopSweeper.desktopChangedDuringVisit { return false }
                    layout = withStaleWindowNumbersDropped(layout, launchDates: Self.launchDates())
                    snapshot = gather(layoutBundles, stageManager: stageManager, on: screen)
                    visit = planHere(snapshot, parked: snapshot.parked)
                }
            }

            // Stage Manager: this desktop has its own stage and strip.
            if stageManager, !visit.inStrip.isEmpty {
                let matched = (visit.placed + visit.inStrip).sorted()
                let stageLayout = SavedLayout(id: layout.id, name: layout.name, createdAt: layout.createdAt, screens: layout.screens,
                                              windows: matched.map { layout.windows[$0] })
                let stage = await buildStage(stageLayout, Set(stageLayout.windows.map(\.bundleID)), failures: failures, only: screen)
                if stage.pointerMoved || DesktopSweeper.desktopChangedDuringVisit { return false }
                if stage.changed {
                    snapshot = gather(layoutBundles, stageManager: stageManager, on: screen)
                    visit = planHere(snapshot, parked: snapshot.parked)
                }
            }

            if DesktopSweeper.userTookOverDuringVisit || DesktopSweeper.desktopChangedDuringVisit { return false }
            await perform(visit.moves, snapshot)
            placed.formUnion(visit.placed)
            elsewhere += visit.elsewhere
            leftInStrip.formUnion(visit.inStrip)
            if !visit.moves.isEmpty { desktopsArranged += 1 }
            if let key = visit.claimed {
                unclaimed.remove(key)
                claimed.insert(key)
                if !stageManager, reached[key.screenID]?.contains(key.number) == true {
                    let showing = WindowInventory.onScreenWindows().filter { screen.frame.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY)) }
                    covered.formUnion(appsWithVisibleWindows(showing, apps: WindowInventory.runningApps(), selfPID: selfPID))
                }
            }
            log.notice("Restore: desktop \(position) of \(screen.id.prefix(8), privacy: .public) taken as \(visit.claimed.map { "\($0.screenID.prefix(8)) \($0.number)" } ?? "none", privacy: .public): \(visit.moves.count) placed, \(visit.elsewhere.count) from elsewhere, \(visit.inStrip.count) left in the strip")
            return true
        }

        // What wasn't placed, per app in layout order.
        let existing = WindowInventory.windowOwners()
        var skipped: [SkippedApp] = []
        var seen = Set<String>()
        for window in layout.windows where seen.insert(window.bundleID).inserted {
            if let failure = failures[window.bundleID] {
                skipped.append(SkippedApp(appName: window.appName, reason: failure == .notInstalled ? .notInstalled : .noWindow))
                continue
            }
            let unplaced = layout.windows.indices.filter { layout.windows[$0].bundleID == window.bundleID && !placed.contains($0) }
            let inStrip = unplaced.filter(leftInStrip.contains)
            let rest = unplaced.filter { !leftInStrip.contains($0) }
            let elsewhereNow = rest.filter { index in layout.windows[index].windowNumber.map { existing[$0] == window.bundleID } ?? false }
            if !inStrip.isEmpty { skipped.append(SkippedApp(appName: window.appName, reason: .stillInStrip(inStrip.count))) }
            if rest.count > elsewhereNow.count {
                skipped.append(SkippedApp(appName: window.appName, reason: .windowsNotFound(rest.count - elsewhereNow.count)))
            }
            if !elsewhereNow.isEmpty { skipped.append(SkippedApp(appName: window.appName, reason: .onAnotherDesktop(elsewhereNow.count))) }
        }
        let missing = sweep.stopped == nil ? missingDesktops(layout: layout, claimed: claimed, connected: Set(screens.map(\.id))) : []

        // Hide the other apps showing on the desktops the layout covers (Stage Manager off only).
        let layoutPIDs = Set(WindowInventory.runningApps().filter { $0.bundleID.map(layoutBundles.contains) ?? false }.map(\.pid))
        let hide = stageManager ? [] : appsToHideAfterSweep(visibleOnCoveredDesktops: covered, layoutPIDs: layoutPIDs, stopped: sweep.stopped)
        for pid in hide {
            NSRunningApplication(processIdentifier: pid)?.hide()
        }

        log.notice("Restored a layout across desktops: stageManager=\(stageManager) \(placed.count) placed on \(desktopsArranged) desktops, \(elsewhere.count) from elsewhere, \(hide.count) apps hidden, \(skipped.count) skips, \(missing.count) desktops missing, \(opened.count) opened, stopped=\(String(describing: sweep.stopped), privacy: .public)")
        return AllDesktopsOutcome(placed: placed.count, desktops: desktopsArranged, elsewhereApps: elsewhere.map { layout.windows[$0].appName },
                                  skipped: skipped, missing: missing, stopped: sweep.stopped)
    }

    /// Moves the windows, one at a time, letting other work run in between, then logs any that
    /// didn't end up exactly in place (some apps refuse a size or position).
    private func perform(_ moves: [PlannedMove], _ snapshot: Snapshot) async {
        let screens = ScreenReader.currentScreens()
        for move in moves {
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
        let missed = moves.filter { move in
            guard let frame = snapshot.axWindows[move.liveID].frame else { return true }
            return abs(frame.minX - move.frame.minX) > 2 || abs(frame.minY - move.frame.minY) > 2
                || abs(frame.width - move.frame.width) > 2 || abs(frame.height - move.frame.height) > 2
        }
        if !missed.isEmpty {
            log.notice("Restore: \(missed.count) of \(moves.count) windows are not exactly where the layout puts them")
        }
    }

    /// Unhides the layout's hidden apps, and gives their windows a moment to come back.
    private func unhideApps(_ layoutBundles: Set<String>) async {
        let hidden = NSWorkspace.shared.runningApplications.filter {
            $0.isHidden && ($0.bundleIdentifier.map(layoutBundles.contains) ?? false)
        }
        if !hidden.isEmpty {
            hidden.forEach { $0.unhide() }
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    private static func launchDates() -> [String: Date] {
        Dictionary(NSWorkspace.shared.runningApplications.compactMap { app in
            app.bundleIdentifier.flatMap { id in app.launchDate.map { (id, $0) } }
        }, uniquingKeysWith: { first, _ in first })
    }

    private func makePlan(_ layout: SavedLayout, _ snapshot: Snapshot, failures: [String: LaunchFailure], stageManager: Bool, parked: Set<Int>) -> RestorePlan {
        let apps = WindowInventory.runningApps()
        let visible = stageManager
            ? []
            : appsWithVisibleWindows(snapshot.onScreen, apps: apps, selfPID: ProcessInfo.processInfo.processIdentifier)
        return planRestore(layout: layout, screens: ScreenReader.currentScreens(), apps: apps, live: snapshot.live,
                           visibleAppPIDs: visible, launchFailures: failures, parked: parked,
                           existingNumbers: WindowInventory.windowOwners())
    }

    /// The layout apps' windows on this desktop. Accessibility lists only the current
    /// desktop's windows. With Stage Manager off, a window must also be showing (or minimised);
    /// with it on, windows parked in the strip count too, and are marked as parked. With `screen`,
    /// only windows whose frame centre is on it (a parked window keeps its stage frame).
    private func gather(_ layoutBundles: Set<String>, stageManager: Bool, on screen: ScreenInfo? = nil) -> Snapshot {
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
                if let screen, !screen.frame.contains(CGPoint(x: item.frame.midX, y: item.frame.midY)) { continue }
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
    /// `changed`: the stage changed. `pointerMoved`: a click stopped because the pointer moved.
    private struct StageOutcome { var changed = false; var pointerMoved = false }

    private func buildStage(_ layout: SavedLayout, _ layoutBundles: Set<String>, failures: [String: LaunchFailure],
                            only: ScreenInfo? = nil) async -> StageOutcome {
        let savedNumbers = Set(layout.windows.compactMap(\.windowNumber))
        // The planned windows that are parked, per pid, in layout order.
        func parkedWanted() -> (snapshot: Snapshot, byPID: [(pid: Int32, parked: Int, showing: Int)], showingFrames: [CGRect],
                                parkedWindows: [(pid: Int32, id: Int, frame: CGRect)]) {
            let snapshot = gather(layoutBundles, stageManager: true, on: only)
            let plan = makePlan(layout, snapshot, failures: failures, stageManager: true, parked: [])
            var byPID: [(pid: Int32, parked: Int, showing: Int)] = []
            let showingFrames = plan.moves.filter { !snapshot.parked.contains($0.liveID) && !$0.unminimize }
                .compactMap { snapshot.axWindows[$0.liveID].frame }
            // A parked window keeps its stage frame, which says which display's strip it is in.
            let parkedWindows = plan.moves.filter { snapshot.parked.contains($0.liveID) }.compactMap { move -> (pid: Int32, id: Int, frame: CGRect)? in
                guard let pid = pid(of: snapshot.live[move.liveID].bundleID), let frame = snapshot.axWindows[move.liveID].frame else { return nil }
                return (pid, move.liveID, frame)
            }
            for move in plan.moves {
                guard let pid = pid(of: snapshot.live[move.liveID].bundleID) else { continue }
                let isParked = snapshot.parked.contains(move.liveID)
                if let i = byPID.firstIndex(where: { $0.pid == pid }) {
                    if isParked { byPID[i].parked += 1 } else { byPID[i].showing += 1 }
                } else {
                    byPID.append((pid, isParked ? 1 : 0, isParked ? 0 : 1))
                }
            }
            return (snapshot, byPID, showingFrames, parkedWindows)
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
        guard state.byPID.contains(where: { $0.parked > 0 }) else { return StageOutcome() }
        var changed = false
        // Every click checks the pointer is still here: moving the mouse at any point stops them.
        let home = StageManager.pointerLocation()

        // 1. Each display has its own stage and strip. On every display with layout windows
        //    parked and none on its stage, bring back that strip's set holding most of them.
        let screens = ScreenReader.currentScreens()
        func centre(_ frame: CGRect) -> CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
        for screen in screens where only == nil || only?.id == screen.id {
            let parkedHere = state.parkedWindows.filter { screen.frame.contains(centre($0.frame)) }
            guard !parkedHere.isEmpty, !state.showingFrames.contains(where: { screen.frame.contains(centre($0)) }) else { continue }
            let onThisStage = { parkedWanted().showingFrames.contains { screen.frame.contains(centre($0)) } }
            // This display's strip set holding most of the layout's windows, if the strip lists one.
            func setHere() -> StageManager.Entry? {
                let entries = StageManager.stripEntries()
                let here = entries.indices.filter { StageManager.display(of: entries[$0], in: screens)?.id == screen.id }
                let plannable = StageManager.plannable(here.map { entries[$0] })
                return setEntryToBringBack(entries: plannable, savedNumbers: savedNumbers, layoutPIDs: Set(parkedHere.map(\.pid)))
                    .map { entries[here[$0]] }
            }
            var set = setHere()
            if set == nil, let id = parkedHere.first?.id {
                // The strip lists only a set's top three windows, so a big set can hide the layout's.
                // Raising one of its windows brings that set back, or, when the app also shows a
                // window on another display, brings the window to the front of its set, so the
                // strip lists it and the set can be clicked (both measured).
                AXUIElementPerformAction(state.snapshot.axWindows[id].element, kAXRaiseAction as CFString)
                _ = await waitFor { onThisStage() || setHere() != nil }
                if onThisStage() {
                    changed = true
                    log.notice("Stage Manager: raised a parked layout window on a display: its set came back")
                } else {
                    set = setHere()
                    log.notice("Stage Manager: raised a parked layout window on a display: \(set == nil ? "no change" : "the strip lists its set now", privacy: .public)")
                }
            }
            var outcome: StageManager.ClickOutcome?
            if let set {
                let result = await StageManager.click(set, shift: false, home: home)
                outcome = result
                log.notice("Stage Manager: clicked the layout's set on a display: \(String(describing: result), privacy: .public)")
            }
            if outcome == .pointerMoved || outcome == .wrongTarget { return StageOutcome(changed: changed, pointerMoved: outcome == .pointerMoved) }
            if outcome == .clicked, await waitFor(onThisStage) { changed = true }
            state = parkedWanted()
        }
        // Nothing of the layout on any stage, and no set to click: activating the first app with
        // windows parked also makes its set the stage.
        if state.showingFrames.isEmpty, let first = state.byPID.first(where: { $0.parked > 0 }),
           let app = NSRunningApplication(processIdentifier: first.pid) {
            app.activate()
            changed = await waitFor({ !parkedWanted().showingFrames.isEmpty }) || changed
            log.notice("Stage Manager: activated the first layout app: \(changed ? "on stage" : "no change", privacy: .public)")
            state = parkedWanted()
        }

        // 2. Add the windows still parked, one Shift-click at a time. At most 12 steps in all,
        //    and at most one raise per app: a raise can bring back a whole set, replacing the stage.
        var givenUp: Set<Int32> = []
        var raised: Set<Int32> = []
        var steps = 0
        while steps < 12, let next = state.byPID.first(where: { $0.parked > 0 && !givenUp.contains($0.pid) }) {
            var entries = StageManager.stripEntries()
            var index = entryToAdd(pid: next.pid, entries: StageManager.plannable(entries, screens: screens), savedNumbers: savedNumbers,
                                   display: only?.id)
            if index == nil, next.showing == 0, !raised.contains(next.pid),
               let id = state.parkedWindows.first(where: { $0.pid == next.pid })?.id {
                // Raising a parked layout window gives a window outside any set an entry of its
                // own, and brings back a set the strip lists without it. (With the app already on
                // stage, raising would replace the stage instead, so not then.)
                raised.insert(next.pid)
                steps += 1
                let onStageBefore = state.showingFrames.count
                AXUIElementPerformAction(state.snapshot.axWindows[id].element, kAXRaiseAction as CFString)
                if await waitFor({ showingCount(next.pid) > 0 }) {
                    state = parkedWanted()
                    changed = true
                    if state.showingFrames.count < onStageBefore {
                        // It replaced a stage holding other layout windows: stop rather than undo step 1.
                        log.notice("Stage Manager: raising a parked layout window replaced a stage; stopping")
                        break
                    }
                    log.notice("Stage Manager: raising a parked layout window brought it onto a stage")
                    continue
                }
                entries = StageManager.stripEntries()
                index = entryToAdd(pid: next.pid, entries: StageManager.plannable(entries, screens: screens), savedNumbers: savedNumbers,
                                   display: only?.id)
            }
            guard let index else {
                log.notice("Stage Manager: no strip entry is fronted by a parked layout app; leaving it")
                givenUp.insert(next.pid)
                continue
            }
            let before = next.showing
            let outcome = await StageManager.click(entries[index], shift: true, home: home)
            steps += 1
            log.notice("Stage Manager: Shift-clicked an entry: \(String(describing: outcome), privacy: .public)")
            if outcome == .pointerMoved || outcome == .wrongTarget { return StageOutcome(changed: changed, pointerMoved: outcome == .pointerMoved) }
            if outcome == .clicked, await waitFor({ showingCount(next.pid) > before }) {
                changed = true
            } else {
                givenUp.insert(next.pid)
            }
            state = parkedWanted()
        }
        return StageOutcome(changed: changed)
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
