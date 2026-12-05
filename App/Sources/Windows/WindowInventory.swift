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

    static func onScreenWindows() -> [OnScreenWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { entry in
            guard let pid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let bounds = (entry[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) })
            else { return nil }
            return OnScreenWindow(
                pid: pid,
                layer: (entry[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0,
                bounds: bounds,
                alpha: (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            )
        }
    }

    /// Accessibility lists a window whether or not it is showing; the window server only lists
    /// the ones on the current desktop. A minimised window counts as here (it can be restored
    /// from the Dock); any other window counts only if the window server shows a normal window
    /// of the same app with the same bounds (within 2 pt on every edge).
    static func isOnCurrentDesktop(_ frame: CGRect, minimized: Bool, pid: pid_t, onScreen: [OnScreenWindow]) -> Bool {
        if minimized { return true }
        return onScreen.contains { window in
            window.pid == pid && window.layer == 0
                && abs(window.bounds.minX - frame.minX) <= 2 && abs(window.bounds.minY - frame.minY) <= 2
                && abs(window.bounds.maxX - frame.maxX) <= 2 && abs(window.bounds.maxY - frame.maxY) <= 2
        }
    }

    /// The windows on the current desktop plus minimised ones, for regular apps other than
    /// this one. Full-screen windows and apps without a bundle ID are left out.
    static func capture() -> Inventory {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let screens = ScreenReader.currentScreens()
        let onScreen = onScreenWindows()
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
            for (index, window) in list.enumerated() {
                guard !window.isFullScreen, let frame = window.frame else { continue }
                let minimized = window.isMinimized
                guard isOnCurrentDesktop(frame, minimized: minimized, pid: app.processIdentifier, onScreen: onScreen),
                      let screen = screenContaining(CGPoint(x: frame.midX, y: frame.midY), in: screens) ?? screens.first
                else { continue }
                windows.append(CapturedWindow(window: window, app: appInfo, bundleID: bundleID, title: window.title,
                                              frame: frame, isMinimized: minimized, indexInApp: index, screen: screen))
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
        log.notice("Inventory: \(inventory.windows.count) windows, unreadable apps: \(inventory.unreadableApps.joined(separator: ", "), privacy: .public)")
        for item in inventory.windows {
            let f = item.frame
            log.notice("Inventory: \(item.app.name, privacy: .public) [\(item.indexInApp)] | \(item.title, privacy: .private) | \(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height)) | minimised=\(item.isMinimized) | screen=\(item.screen.id, privacy: .public)")
        }
    }
    #endif
}
