import AppKit
import ArrangeCore
import os

private let log = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "Inventory")

/// A window on the current desktop (or minimised), read for saving a layout.
struct CapturedWindow {
    let window: AXWindow
    let app: RunningAppInfo
    let bundleID: String
    let title: String
    let frame: CGRect
    let isMinimized: Bool
    let indexInApp: Int
    let screen: ScreenInfo
    /// The window server's number, when the window could be linked to exactly one.
    let windowNumber: Int?
    /// Parked in Stage Manager's strip rather than on a stage.
    let inStrip: Bool
    /// Its desktop's position on its screen, from the left, when saved from all desktops: for a
    /// window on every desktop, the first one it was seen on.
    var desktop: Int? = nil
    /// Seen on more than one desktop: shown on every desktop ("Assign To: All Desktops").
    var onEveryDesktop = false
}

/// What "Save All Desktops…" found.
struct AllDesktopsCapture {
    let inventory: Inventory
    /// Per screen, the desktops found; nil when the sweep finished and every screen had one desktop.
    let desktops: [SavedScreenDesktops]?
    let sweep: DesktopSweeper.Result
}

struct Inventory {
    let windows: [CapturedWindow]
    /// Names of apps that didn't answer when asked for their windows.
    let unreadableApps: [String]
}

/// Reads what is on screen now: apps from NSWorkspace, windows from the Accessibility API,
/// and the window server's on-screen list to tell which windows are on the current desktop.
@MainActor
enum WindowInventory {
    static func runningApps() -> [RunningAppInfo] {
        NSWorkspace.shared.runningApplications.map(info)
    }

    /// Every window number the window server lists now, on any desktop, parked windows included,
    /// with the bundle ID of the app owning it.
    static func windowOwners() -> [Int: String] {
        let bundles = Dictionary(NSWorkspace.shared.runningApplications.compactMap { app in
            app.bundleIdentifier.map { (app.processIdentifier, $0) }
        }, uniquingKeysWith: { first, _ in first })
        let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        var owners: [Int: String] = [:]
        for window in all {
            if let number = (window[kCGWindowNumber as String] as? NSNumber)?.intValue,
               let pid = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, let bundle = bundles[pid] {
                owners[number] = bundle
            }
        }
        return owners
    }

    static func onScreenWindows() -> [OnScreenWindow] {
        serverWindows([.optionOnScreenOnly, .excludeDesktopElements]).map(\.window)
    }

    /// Bundle IDs of regular apps with a real window that isn't showing here: on another
    /// desktop (or otherwise off screen). Used to tell "closed" from "elsewhere".
    static func bundlesWithWindowsElsewhere() -> Set<String> {
        let offScreen = serverWindows([.optionAll, .excludeDesktopElements]).filter { !$0.isOnScreen }.map(\.window)
        let apps = runningApps()
        let pids = appsWithVisibleWindows(offScreen, apps: apps, selfPID: ProcessInfo.processInfo.processIdentifier)
        return Set(apps.filter { pids.contains($0.pid) }.compactMap(\.bundleID))
    }

    private static func serverWindows(_ options: CGWindowListOption) -> [(window: OnScreenWindow, isOnScreen: Bool)] {
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { entry in
            guard let pid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let number = (entry[kCGWindowNumber as String] as? NSNumber)?.intValue,
                  let bounds = (entry[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) })
            else { return nil }
            let window = OnScreenWindow(
                pid: pid,
                layer: (entry[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0,
                bounds: bounds,
                alpha: (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1,
                number: number
            )
            return (window, (entry[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? false)
        }
    }

    /// The windows on the current desktop plus minimised ones, for regular apps other than
    /// this one. Full-screen windows and apps without a bundle ID are left out. With Stage
    /// Manager on, windows that aren't showing are included too, marked `inStrip`: windows parked
    /// in the strip, and also the windows of hidden apps, which can't be told apart from them.
    /// Captures every desktop of every screen: steps through them (the screens slide), keeping on
    /// each what `capture()` finds on the screen being swept, and returns each screen to where it was.
    static func captureAllDesktops() async -> AllDesktopsCapture {
        let screens = ScreenReader.currentScreens()
        var windows: [CapturedWindow] = []
        var unreadable: [String] = []
        let sweep = await DesktopSweeper.sweep(screens: screens) { screen, position in
            let inventory = capture()
            for var window in inventory.windows where window.screen.id == screen.id {
                window.desktop = position
                windows.append(window)
            }
            for name in inventory.unreadableApps where !unreadable.contains(name) { unreadable.append(name) }
            return true
        }
        let everywhere = seenMoreThanOnce(windows.map(\.windowNumber))
        windows = firstSightings(windows.map(\.windowNumber)).map { windows[$0] }
        for index in windows.indices {
            windows[index].onEveryDesktop = windows[index].windowNumber.map(everywhere.contains) ?? false
        }
        let oneDesktopEach = sweep.stopped == nil && sweep.screens.allSatisfy { $0.count <= 1 }
        if oneDesktopEach {
            for index in windows.indices { windows[index].desktop = nil }
        }
        let desktops = oneDesktopEach ? nil : sweep.screens.map {
            SavedScreenDesktops(screenID: $0.screenID, count: $0.count, reached: $0.visited)
        }
        return AllDesktopsCapture(inventory: Inventory(windows: windows, unreadableApps: unreadable), desktops: desktops, sweep: sweep)
    }

    static func capture() -> Inventory {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let screens = ScreenReader.currentScreens()
        let onScreen = onScreenWindows()
        // With Stage Manager on, windows parked in the strip are on this desktop too.
        let stageManager = StageManager.isOn
        var windows: [CapturedWindow] = []
        var unreadable: [String] = []
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && app.processIdentifier != selfPID {
            let appInfo = info(app)
            guard let bundleID = app.bundleIdentifier else { continue }
            guard let list = AXWindow.windowList(ofPID: app.processIdentifier) else {
                unreadable.append(appInfo.name)
                continue
            }
            let readable = list.enumerated().compactMap { index, window -> (index: Int, window: AXWindow, frame: CGRect, minimized: Bool)? in
                guard !window.isFullScreen, let frame = window.frame else { return nil }
                return (index, window, frame, window.isMinimized)
            }
            let links = linkWindows(readable.map { ($0.frame, $0.minimized) }, pid: app.processIdentifier, onScreen: onScreen)
            for (item, link) in zip(readable, links) where link.isShowing || stageManager {
                guard let screen = screenContaining(CGPoint(x: item.frame.midX, y: item.frame.midY), in: screens) ?? screens.first else { continue }
                windows.append(CapturedWindow(window: item.window, app: appInfo, bundleID: bundleID, title: item.window.title,
                                              frame: item.frame, isMinimized: item.minimized, indexInApp: item.index, screen: screen,
                                              windowNumber: link.number, inStrip: !link.isShowing))
            }
        }
        return Inventory(windows: windows, unreadableApps: unreadable)
    }

    private static func info(_ app: NSRunningApplication) -> RunningAppInfo {
        RunningAppInfo(
            pid: app.processIdentifier,
            bundleID: app.bundleIdentifier,
            name: app.localizedName ?? app.bundleIdentifier ?? "App \(app.processIdentifier)",
            isRegular: app.activationPolicy == .regular,
            isHidden: app.isHidden
        )
    }

    #if DEBUG
    /// Debug: logs what Save Layout… would offer. Titles are logged as private.
    static func logInventory() {
        let inventory = capture()
        log.notice("Inventory: Stage Manager on=\(StageManager.isOn), strip entries=\(StageManager.stripEntries().count), elsewhere=\(bundlesWithWindowsElsewhere().sorted().joined(separator: ","), privacy: .public)")
        log.notice("Inventory: \(inventory.windows.count) windows, unreadable apps: \(inventory.unreadableApps.joined(separator: ", "), privacy: .public)")
        for item in inventory.windows {
            let f = item.frame
            log.notice("Inventory: \(item.app.name, privacy: .public) [\(item.indexInApp)] | \(item.title, privacy: .private) | \(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height)) | minimised=\(item.isMinimized) | number=\(item.windowNumber.map(String.init) ?? "none", privacy: .public) | screen=\(item.screen.id.prefix(8), privacy: .public)")
        }
    }
    #endif
}
