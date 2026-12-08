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
    /// Set by the app: runs the menu's restore for a saved layout, for the `restore:<name>` step.
    static var restore: ((String) async -> String)?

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
            if verb == "ids", let app = app(named: name) {
                let pid = app.processIdentifier
                let onScreen = WindowInventory.onScreenWindows()
                let readable = AXWindow.windows(ofPID: pid).compactMap { w in w.frame.map { (frame: $0, minimized: w.isMinimized) } }
                let links = linkWindows(readable, pid: pid, onScreen: onScreen)
                let ax = zip(readable, links).map { "\(Int($0.0.frame.minX)),\(Int($0.0.frame.minY)) \(Int($0.0.frame.width))x\(Int($0.0.frame.height)) \($0.1.isShowing ? "shown" : "parked") #\($0.1.number.map(String.init) ?? "-")" }
                let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
                let cg = all.filter { ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid && ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 }
                    .compactMap { w -> String? in
                        guard let n = (w[kCGWindowNumber as String] as? NSNumber)?.intValue,
                              let b = w[kCGWindowBounds as String] as? [String: Any],
                              let rect = CGRect(dictionaryRepresentation: b as CFDictionary), rect.width >= 60 else { return nil }
                        let on = (w[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue == true
                        return "#\(n) \(Int(rect.width))x\(Int(rect.height))\(on ? " on" : "")"
                    }
                let owners = windowOwners()
                let entries = StageManager.stripEntries().filter { $0.windowIDs.contains { owners[$0] == pid } }.map { "\($0.windowIDs)" }
                log.notice("Probe ids \(name): AX=[\(ax.joined(separator: " | "))] CG=[\(cg.joined(separator: ", "))] entries=\(entries)")
                continue
            }
            if verb == "spaces" {
                let screens = ScreenReader.currentScreens()
                for entry in StageManager.stripEntries() {
                    let display = StageManager.display(of: entry, in: screens)
                    log.notice("Probe space: \(entry.title) frame=\(String(describing: entry.frame)) space=\(String(describing: entry.spaceFrame)) display=\(display.map { "\($0.frame)" } ?? "nil")")
                }
                continue
            }
            if verb == "spaceleft" || verb == "spaceright" {
                // ⌃← / ⌃→ as the keyboard sends them, with the pointer on screen <arg> if given;
                // logs when the Space change notification and the visible windows change.
                let screens = ScreenReader.currentScreens()
                let home = CGEvent(source: nil)?.location ?? .zero
                if let i = Int(name), screens.indices.contains(i) {
                    let f = screens[i].frame
                    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: f.midX, y: f.midY), mouseButton: .left)?.post(tap: .cghidEventTap)
                    try? await Task.sleep(for: .milliseconds(150))
                }
                let before = Set(WindowInventory.capture().windows.filter { !$0.inStrip }.map(\.app.name))
                let t0 = Date()
                let notes = OSAllocatedUnfairLock(initialState: [Int]())
                let observer = NSWorkspace.shared.notificationCenter.addObserver(
                    forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
                    notes.withLock { $0.append(Int(Date().timeIntervalSince(t0) * 1000)) }
                }
                let key: CGKeyCode = verb == "spaceleft" ? 123 : 124
                for down in [true, false] {
                    let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)
                    event?.flags = [.maskControl, .maskSecondaryFn, .maskNumericPad]
                    event?.post(tap: .cghidEventTap)
                }
                var changedAt: Int?
                var visible = before
                for _ in 0..<20 {
                    try? await Task.sleep(for: .milliseconds(100))
                    visible = Set(WindowInventory.capture().windows.filter { !$0.inStrip }.map(\.app.name))
                    if changedAt == nil, visible != before { changedAt = Int(Date().timeIntervalSince(t0) * 1000) }
                }
                NSWorkspace.shared.notificationCenter.removeObserver(observer)
                CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: home, mouseButton: .left)?.post(tap: .cghidEventTap)
                log.notice("Probe \(verb)\(name.isEmpty ? "" : " pointer on screen \(name)"): notifications at \(notes.withLock { $0 }) ms; windows changed at \(changedAt.map { "\($0) ms" } ?? "never"); visible \(visible.sorted())")
                continue
            }
            if verb == "watch" {
                // Does the user-input watch see posted events, and tell the app's marked ones apart?
                // Posts a marked, then an unmarked, pointer move to where the pointer already is.
                let watch = SyntheticInput.Watch(matching: [.mouseMoved])
                let at = CGEvent(source: nil)?.location ?? .zero
                if let marked = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: at, mouseButton: .left) {
                    SyntheticInput.post(marked)
                }
                try? await Task.sleep(for: .milliseconds(300))
                let afterMarked = watch.userActed
                CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: at, mouseButton: .left)?.post(tap: .cghidEventTap)
                try? await Task.sleep(for: .milliseconds(300))
                log.notice("Probe watch: after marked move userActed=\(afterMarked); after unmarked move userActed=\(watch.userActed)")
                watch.stop()
                continue
            }
            if verb == "restore" {
                log.notice("Probe restore \(name): \(await restore?(name) ?? "no restore hook")")
                continue
            }
            if verb == "flags" {
                let hid = CGEventSource.flagsState(.hidSystemState)
                let session = CGEventSource.flagsState(.combinedSessionState)
                log.notice("Probe flags: hid shift=\(hid.contains(.maskShift)) session shift=\(session.contains(.maskShift)) (hid raw \(hid.rawValue), session raw \(session.rawValue))")
                continue
            }
            if verb == "look" {
                log.notice("Probe look: \(state())")
                continue
            }
            let outcome = await perform(verb, app: name)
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

    private static func perform(_ verb: String, app name: String) async -> String {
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
        case "hide":
            return "hide() returned \(NSRunningApplication(processIdentifier: pid)?.hide() ?? false)"
        case "raiseshown":
            let onScreen = WindowInventory.onScreenWindows()
            let windows = AXWindow.windows(ofPID: pid)
            let readable = windows.compactMap { w in w.frame.map { (frame: $0, minimized: w.isMinimized) } }
            let links = linkWindows(readable, pid: pid, onScreen: onScreen)
            guard let index = links.firstIndex(where: { $0.isShowing }) else { return "no showing \(name) window" }
            let error = AXUIElementPerformAction(windows[index].element, kAXRaiseAction as CFString)
            return "AXRaise on showing window \(index): AXError \(error.rawValue)"
        case "raise":
            let onScreen = WindowInventory.onScreenWindows()
            let windows = AXWindow.windows(ofPID: pid)
            let readable = windows.compactMap { w in w.frame.map { (frame: $0, minimized: w.isMinimized) } }
            let links = linkWindows(readable, pid: pid, onScreen: onScreen)
            guard let index = links.firstIndex(where: { !$0.isShowing }) ?? (verb == "raise" ? links.indices.first : nil) else { return "no \(name) window" }
            let error = AXUIElementPerformAction(windows[index].element, kAXRaiseAction as CFString)
            return "AXRaise on window \(index): AXError \(error.rawValue)"
        case "shift", "click":
            let owners = windowOwners()
            guard let entry = StageManager.stripEntries().first(where: { $0.windowIDs.contains { owners[$0] == pid } }) else {
                return "no strip entry holds a \(name) window"
            }
            return "\(verb) (guarded): \(await StageManager.click(entry, shift: verb == "shift", home: StageManager.pointerLocation()))"
        case "reveal":
            let owners = windowOwners()
            guard let entry = StageManager.stripEntries().first(where: { $0.windowIDs.contains { owners[$0] == pid } }), let f0 = entry.frame else {
                return "no entry"
            }
            let home = CGEvent(source: nil)?.location ?? .zero
            func move(_ p: CGPoint) {
                CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
            }
            for step in stride(from: 80.0, through: 0.0, by: -8.0) {
                move(CGPoint(x: step, y: f0.midY)); try? await Task.sleep(for: .milliseconds(20))
            }
            var lines: [String] = []
            for tick in 0..<15 {
                move(CGPoint(x: 0, y: f0.midY + Double(tick % 2)))
                try? await Task.sleep(for: .milliseconds(100))
                let e = StageManager.stripEntries().first { $0.windowIDs == entry.windowIDs }
                guard let f = e?.frame else { lines.append("gone"); continue }
                var hit: AXUIElement?
                AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(f.midX), Float(f.midY), &hit)
                var hitPID: pid_t = 0
                if let hit { AXUIElementGetPid(hit, &hitPID) }
                lines.append("x=\(Int(f.minX)) hit=\(hit.flatMap { $0.string(kAXRoleAttribute) } ?? "-")/\(hitPID)")
            }
            move(home)
            return lines.joined(separator: " ; ")
        case "hit":
            let owners = windowOwners()
            guard let entry = StageManager.stripEntries().first(where: { $0.windowIDs.contains { owners[$0] == pid } }), let f = entry.frame else {
                return "no entry"
            }
            var hit: AXUIElement?
            let error = AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(f.midX), Float(f.midY), &hit)
            guard let hit else { return "hit test error \(error.rawValue)" }
            var hitPID: pid_t = 0
            AXUIElementGetPid(hit, &hitPID)
            return "at \(Int(f.midX)),\(Int(f.midY)): role=\(hit.string(kAXRoleAttribute) ?? "-") pid=\(hitPID) isEntry=\(CFEqual(hit, entry.element))"
        case "nudge":
            let onScreen = WindowInventory.onScreenWindows()
            let windows = AXWindow.windows(ofPID: pid)
            let readable = windows.compactMap { w in w.frame.map { (frame: $0, minimized: w.isMinimized) } }
            let links = linkWindows(readable, pid: pid, onScreen: onScreen)
            var count = 0
            for (index, link) in links.enumerated() where link.isShowing {
                var origin = CGPoint(x: readable[index].frame.minX, y: readable[index].frame.minY + 50)
                AXUIElementSetAttributeValue(windows[index].element, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
                count += 1
            }
            return "nudged \(count) windows down by 50"
        case "shove":
            // Moves the app's first showing window by 120,90 and shrinks it by 200x150, so a restore has work to do.
            let onScreen = WindowInventory.onScreenWindows()
            let windows = AXWindow.windows(ofPID: pid)
            let readable = windows.compactMap { w in w.frame.map { (frame: $0, minimized: w.isMinimized) } }
            guard readable.count == windows.count else { return "\(name): a window has no frame" }
            let links = linkWindows(readable, pid: pid, onScreen: onScreen)
            guard let index = links.firstIndex(where: { $0.isShowing }) else { return "no showing \(name) window" }
            let f = readable[index].frame
            var size = CGSize(width: max(400, f.width - 200), height: max(300, f.height - 150))
            var origin = CGPoint(x: f.minX + 120, y: f.minY + 90)
            let e1 = AXUIElementSetAttributeValue(windows[index].element, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!)
            let e2 = AXUIElementSetAttributeValue(windows[index].element, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
            return "shoved \(name) window #\(links[index].number.map(String.init) ?? "-") from \(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height)): AXError \(e1.rawValue)/\(e2.rawValue)"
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
        event.flags = shift ? .maskShift : []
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
