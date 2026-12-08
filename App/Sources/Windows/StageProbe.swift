#if DEBUG
import AppKit
import ArrangeCore
import os

private let logger = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "StageProbe")

/// Logs and also appends to debug/probe.log, which outlives the unified log's short window.
private enum log {
    static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Arrange It All/debug/probe.log")
    static func notice(_ message: String) {
        logger.notice("\(message)")
        let stamp = Date().formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().second().secondFraction(.fractional(3)))
        let line = Data("\(stamp) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: file) {
            handle.seekToEndOfFile(); handle.write(line); try? handle.close()
        } else {
            try? line.write(to: file)
        }
    }
}

/// Debug experiment on Stage Manager. `ARRANGE_IT_ALL_STAGE_PROBE` holds steps separated by ";":
/// `look`, `press:<App>`, `add:<App>`, `activate:<App>`, `raise:<App>`, `wait:<ms>`.
/// After each action it logs the state whenever it changes, for 2.5 s. App names only, no titles.
@MainActor
enum StageProbe {
    static func run(_ spec: String) async {
        log.notice("Probe start: \(spec)")
        var last = state()
        log.notice("Probe initial: \(last)")
        for step in spec.split(separator: ";").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
            let verb = parts[0]
            let name = parts.count > 1 ? parts[1] : ""
            if verb == "wait" {
                try? await Task.sleep(for: .milliseconds(Int(name) ?? 1000))
                continue
            }
            if verb == "look" {
                log.notice("Probe look: \(state())")
                continue
            }
            let outcome = perform(verb, app: name)
            log.notice("Probe step \(step): \(outcome)")
            let start = Date()
            while Date().timeIntervalSince(start) < 2.5 {
                try? await Task.sleep(for: .milliseconds(200))
                let now = state()
                if now != last {
                    log.notice("Probe +\(Int(Date().timeIntervalSince(start) * 1000))ms: \(now)")
                    last = now
                }
            }
        }
        log.notice("Probe done")
    }

    private static func app(named name: String) -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { $0.activationPolicy == .regular && $0.localizedName == name }
    }

    private static func perform(_ verb: String, app name: String) -> String {
        guard let app = app(named: name) else { return "no running app named \(name)" }
        let pid = app.processIdentifier
        switch verb {
        case "press", "add":
            let owners = windowOwners()
            guard let entry = StageManager.stripEntries().first(where: { $0.windowIDs.contains { owners[$0] == pid } }) else {
                return "no strip entry holds a \(name) window"
            }
            let error = AXUIElementPerformAction(entry.element, (verb == "press" ? kAXPressAction : "AXAddToStage") as CFString)
            return "AXError \(error.rawValue) on entry at \(entry.frame.map { "\(Int($0.minX)),\(Int($0.minY))" } ?? "-")"
        case "activate":
            return "activate() returned \(app.activate())"
        case "raise":
            let onScreen = WindowInventory.onScreenWindows()
            let windows = AXWindow.windows(ofPID: pid)
            let readable = windows.compactMap { w in w.frame.map { (frame: $0, minimized: w.isMinimized) } }
            let links = linkWindows(readable, pid: pid, onScreen: onScreen)
            guard let index = links.firstIndex(where: { !$0.isShowing }) else { return "no parked \(name) window" }
            let error = AXUIElementPerformAction(windows[index].element, kAXRaiseAction as CFString)
            return "AXRaise on window \(index): AXError \(error.rawValue)"
        case "shift", "click":
            let owners = windowOwners()
            let holds: (StageManager.Entry) -> Bool = { $0.windowIDs.contains { owners[$0] == pid } }
            guard var entry = StageManager.stripEntries().first(where: holds), var frame = entry.frame else {
                return "no strip entry holds a \(name) window"
            }
            let screens = ScreenReader.currentScreens()
            let home = CGEvent(source: nil)?.location ?? .zero
            let visible: (CGRect) -> Bool = { f in screens.contains { $0.frame.contains(CGPoint(x: f.midX, y: f.midY)) } }
            var revealed = false
            if !visible(frame) {
                // Tucked away: the strip slides in when the pointer reaches the display's left edge.
                guard let screen = screens.first(where: { $0.frame.minY <= frame.midY && frame.midY < $0.frame.maxY && $0.frame.minX > frame.minX }) else {
                    return "entry off-screen and no display to its right"
                }
                // Slide in from 80 pt out, then hold at the edge, nudging, until the strip shows (up to 1.5 s).
                for step in stride(from: 80.0, through: 0.0, by: -8.0) {
                    post(.mouseMoved, at: CGPoint(x: screen.frame.minX + step, y: frame.midY), shift: false)
                    Thread.sleep(forTimeInterval: 0.02)
                }
                var shown: StageManager.Entry?
                for tick in 0..<15 {
                    post(.mouseMoved, at: CGPoint(x: screen.frame.minX, y: frame.midY + Double(tick % 2)), shift: false)
                    Thread.sleep(forTimeInterval: 0.1)
                    if let e = StageManager.stripEntries().first(where: holds), let f = e.frame, visible(f) { shown = e; break }
                }
                guard let again = shown, let f = again.frame else {
                    post(.mouseMoved, at: home, shift: false)
                    return "strip did not slide in"
                }
                entry = again; frame = f; revealed = true
            }
            let point = CGPoint(x: frame.midX, y: frame.midY)
            post(.mouseMoved, at: point, shift: false)
            Thread.sleep(forTimeInterval: 0.15)
            post(.leftMouseDown, at: point, shift: verb == "shift")
            Thread.sleep(forTimeInterval: 0.05)
            post(.leftMouseUp, at: point, shift: verb == "shift")
            Thread.sleep(forTimeInterval: 0.1)
            post(.mouseMoved, at: home, shift: false)
            return "\(verb)-clicked entry at \(Int(point.x)),\(Int(point.y))\(revealed ? " after revealing the strip" : "")"
        case "move", "main":
            let onScreen = WindowInventory.onScreenWindows()
            let windows = AXWindow.windows(ofPID: pid)
            let readable = windows.compactMap { w in w.frame.map { (frame: $0, minimized: w.isMinimized) } }
            let links = linkWindows(readable, pid: pid, onScreen: onScreen)
            guard let index = links.firstIndex(where: { !$0.isShowing }) else { return "no parked \(name) window" }
            if verb == "main" {
                let a = AXUIElementSetAttributeValue(windows[index].element, kAXMainAttribute as CFString, kCFBooleanTrue)
                let b = AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
                return "AXMain on window \(index): \(a.rawValue), AXFrontmost: \(b.rawValue)"
            }
            var origin = CGPoint(x: readable[index].frame.minX + 40, y: readable[index].frame.minY + 40)
            let value = AXValueCreate(.cgPoint, &origin)!
            let error = AXUIElementSetAttributeValue(windows[index].element, kAXPositionAttribute as CFString, value)
            return "moved window \(index) by 40,40: AXError \(error.rawValue)"
        default:
            return "unknown step"
        }
    }

    private static func post(_ type: CGEventType, at point: CGPoint, shift: Bool) {
        guard let event = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type,
                                  mouseCursorPosition: point, mouseButton: .left) else { return }
        if shift { event.flags = .maskShift }
        event.post(tap: .cghidEventTap)
    }

    /// Window-server number → owning pid, for every window.
    private static func windowOwners() -> [Int: pid_t] {
        let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        var owners: [Int: pid_t] = [:]
        for window in all {
            if let number = (window[kCGWindowNumber as String] as? NSNumber)?.intValue,
               let pid = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value {
                owners[number] = pid
            }
        }
        return owners
    }

    /// "stage=[App×n@screen…] parked=[App×n] strip=[x,y:App+App …]"
    private static func state() -> String {
        let onScreen = WindowInventory.onScreenWindows()
        let screens = ScreenReader.currentScreens()
        var showing: [String] = []
        var parked: [String] = []
        var names: [pid_t: String] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            let name = app.localizedName ?? "?"
            names[app.processIdentifier] = name
            let readable = AXWindow.windows(ofPID: app.processIdentifier).compactMap { w in w.frame.map { (frame: $0, minimized: w.isMinimized) } }
            guard !readable.isEmpty else { continue }
            let links = linkWindows(readable, pid: app.processIdentifier, onScreen: onScreen)
            let shownFrames = zip(readable, links).filter { $0.1.isShowing && !$0.0.minimized }.map(\.0.frame)
            if !shownFrames.isEmpty {
                let where_ = Set(shownFrames.map { frame in
                    screens.firstIndex { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }.map(String.init) ?? "?"
                }).sorted().joined(separator: "+")
                showing.append("\(name)×\(shownFrames.count)@\(where_)")
            }
            let hidden = links.filter { !$0.isShowing }.count
            if hidden > 0 { parked.append("\(name)×\(hidden)") }
        }
        let owners = windowOwners()
        let strip = StageManager.stripEntries().map { entry -> String in
            let apps = Set(entry.windowIDs.compactMap { owners[$0] }.map { names[$0] ?? "pid\($0)" }).sorted().joined(separator: "+")
            let at = entry.frame.map { "\(Int($0.minX)),\(Int($0.minY))" } ?? "-"
            return "\(at):\(apps.isEmpty ? "?" : apps)(\(entry.windowIDs.count))"
        }
        return "stage=[\(showing.sorted().joined(separator: ", "))] parked=[\(parked.sorted().joined(separator: ", "))] strip=[\(strip.joined(separator: " "))]"
    }
}
#endif
