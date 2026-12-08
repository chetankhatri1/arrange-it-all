#if DEBUG
import AppKit
import ArrangeCore
import os

private let logger = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "DragTest")

/// Debug driver for the drag picker: real title-bar drags made of synthetic mouse events.
/// `ARRANGE_IT_ALL_DRAG_TEST` holds steps separated by ";":
/// - `box:<App>:<layout>:<zone>:<screen>`: drop on the strip cell (indices into BuiltInLayouts.all, its zones, screens)
/// - `edge:<App>:<screen>:<left|right|top|bottom|topleft|topright|bottomleft|bottomright>`: drop at that edge
/// - `esc:<App>:<screen>`: drag onto a cell, press Esc, then drop
/// - `plain:<App>:<screen>`: drag 300 pt into the middle of the screen and drop (an ordinary move)
/// - `select:<App>`: drag inside the window's content (text selection), not its title bar
/// Each step logs the target the app logged and where the window ended up. Writes to debug/dragtest.log.
@MainActor
enum DragTest {
    static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Arrange It All/debug/dragtest.log")

    static func note(_ message: String) {
        logger.notice("\(message, privacy: .public)")
        let line = Data("\(Date().formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().second())) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: file) { handle.seekToEndOfFile(); handle.write(line); try? handle.close() } else { try? line.write(to: file) }
    }

    /// Set by the app: pauses or resumes the drag picker, for steps prefixed `paused-`.
    static var setPickerEnabled: ((Bool) -> Void)?
    /// Steps prefixed `hold-` stop moving for 1.2 s mid-drag, button still down (a trackpad pause).
    private static var holdMidDrag = false

    static func run(_ spec: String) async {
        let home = CGEvent(source: nil)?.location ?? .zero
        note("Drag test start: \(spec)")
        for step in spec.split(separator: ";").map(String.init) {
            var parts = step.split(separator: ":").map(String.init)
            let paused = parts.first?.hasPrefix("paused-") == true
            if paused { parts[0].removeFirst("paused-".count); setPickerEnabled?(false); note("(picker paused for this step)") }
            holdMidDrag = parts.first?.hasPrefix("hold-") == true
            if holdMidDrag { parts[0].removeFirst("hold-".count) }
            await runStep(parts)
            holdMidDrag = false
            if paused { setPickerEnabled?(true) }
            try? await Task.sleep(for: .milliseconds(700))
        }
        post(.mouseMoved, at: home)
        note("Drag test done")
    }

    private static func runStep(_ parts: [String]) async {
        if parts.first == "strip" {
            for (i, sc) in ScreenReader.currentScreens().enumerated() {
                let strip = makeStrip(layouts: BuiltInLayouts.all, on: sc)
                let all = strip.thumbnails.reduce(CGRect.null) { $0.union($1.frame) }
                note("screen \(i) \(rect(sc.frame)): strip thumbnails span \(rect(all))")
            }
            return
        }
        if parts.first == "roles", parts.count == 2, let app = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == parts[1] }) {
            let onScreen = WindowInventory.onScreenWindows()
            let windows = AXWindow.windows(ofPID: app.processIdentifier)
            let readable = windows.compactMap { w in w.frame.map { (frame: $0, minimized: w.isMinimized) } }
            for (i, link) in linkWindows(readable, pid: app.processIdentifier, onScreen: onScreen).enumerated() where link.isShowing {
                let f = readable[i].frame
                var row: [String] = []
                for fraction in stride(from: 0.1, through: 0.98, by: 0.08) {
                    let p = CGPoint(x: f.minX + f.width * fraction, y: f.minY + 14)
                    var hit: AXUIElement?
                    AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &hit)
                    var hitPID: pid_t = 0
                    if let hit { AXUIElementGetPid(hit, &hitPID) }
                    row.append("\(Int(fraction * 100))%:\(hit.flatMap { $0.string(kAXRoleAttribute) } ?? "-")\(hitPID == app.processIdentifier ? "" : "(other)")")
                }
                note("window \(rect(f)): " + row.joined(separator: " "))
            }
            return
        }
        guard parts.count >= 2, let app = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == parts[1] }) else {
            note("\(parts.joined(separator: ":")): no such app"); return
        }
        let screens = ScreenReader.currentScreens()
        guard let (window, grab) = titleBarPoint(pid: app.processIdentifier) else {
            note("\(parts.joined(separator: ":")): no window with a safe title-bar point"); return
        }
        let start = window.frame ?? .zero
        func screen(_ index: String) -> ScreenInfo? { Int(index).flatMap { screens.indices.contains($0) ? screens[$0] : nil } }

        var drop: CGPoint
        var pressEscape = false
        switch parts[0] {
        case "box", "esc":
            let s = parts[0] == "box" ? parts : ["box", parts[1], "2", "0", parts[2]]
            guard s.count == 5, let l = Int(s[2]), let z = Int(s[3]), let sc = screen(s[4]) else { note("bad step"); return }
            let strip = makeStrip(layouts: BuiltInLayouts.all, on: sc)
            let cell = strip.thumbnails[l].cells[z]
            drop = CGPoint(x: cell.midX, y: cell.midY)
            pressEscape = parts[0] == "esc"
        case "edge":
            guard parts.count == 4, let sc = screen(parts[2]) else { note("bad step"); return }
            let f = sc.frame
            let x: CGFloat = parts[3].contains("left") ? f.minX + 1 : parts[3].contains("right") ? f.maxX - 2
                : parts[3] == "sharedbottom" ? f.midX : f.midX + f.width / 4
            let y: CGFloat = parts[3].hasPrefix("top") ? f.minY + 1 : parts[3].hasPrefix("bottom") || parts[3] == "sharedbottom" ? f.maxY - 2 : f.midY
            drop = CGPoint(x: x, y: y)
        case "plain":
            guard parts.count == 3, let sc = screen(parts[2]) else { note("bad step"); return }
            drop = CGPoint(x: sc.frame.midX - 150, y: sc.frame.midY)
        case "select":
            let content = CGPoint(x: start.midX - 100, y: start.midY)
            await drag(from: content, to: CGPoint(x: content.x + 200, y: content.y + 40), escape: false, window: window)
            note("select \(parts[1]): window \(rect(start)) → \(rect(window.frame ?? .zero)) (should not move)")
            return
        default:
            note("unknown step \(parts[0])"); return
        }
        var hit: AXUIElement?
        AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(grab.x), Float(grab.y), &hit)
        note("  grab \(Int(grab.x)),\(Int(grab.y)) hits \(hit.flatMap { $0.string(kAXRoleAttribute) } ?? "-")")
        await drag(from: grab, to: drop, escape: pressEscape, window: window)
        try? await Task.sleep(for: .milliseconds(600))
        let end = window.frame ?? .zero
        let expected = resolveTarget(at: drop, screens: screens, strip: screen(parts.count > 2 ? parts.last! : "0").map { makeStrip(layouts: BuiltInLayouts.all, on: screenContaining(drop, in: screens) ?? $0) })
            .flatMap { target in targetFrame(for: target, screens: screens).map { (target, $0) } }
        let verdict: String
        if let (target, frame) = expected, !pressEscape, parts[0] != "plain" {
            let exact = abs(end.minX - frame.minX) <= 2 && abs(end.minY - frame.minY) <= 2 && abs(end.width - frame.width) <= 2 && abs(end.height - frame.height) <= 2
            let inside = frame.insetBy(dx: -2, dy: -2).contains(end)
            verdict = "target \(target.layoutID) box \(target.zoneIndex) \(rect(frame)) → \(exact ? "EXACT" : inside ? "INSIDE (fixed size?)" : "MISS")"
        } else {
            verdict = "no snap expected"
        }
        note("\(parts.joined(separator: ":")): window \(rect(start)) → \(rect(end)); \(verdict)")
    }

    /// A point on the window's title bar that hits the window itself or its title, never a
    /// button, tab or field.
    private static func titleBarPoint(pid: pid_t) -> (AXWindow, CGPoint)? {
        let onScreen = WindowInventory.onScreenWindows()
        let windows = AXWindow.windows(ofPID: pid)
        let readable = windows.compactMap { w in w.frame.map { (frame: $0, minimized: w.isMinimized) } }
        guard readable.count == windows.count else { return nil }
        let links = linkWindows(readable, pid: pid, onScreen: onScreen)
        for (index, link) in links.enumerated() where link.isShowing && !readable[index].minimized {
            let f = readable[index].frame
            for point in [CGPoint(x: f.midX, y: f.minY + 12), CGPoint(x: f.midX + f.width / 4, y: f.minY + 12),
                          CGPoint(x: f.midX, y: f.minY + 5), CGPoint(x: f.minX + 110, y: f.minY + 12)] {
                var hit: AXUIElement?
                guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success, let hit else { continue }
                var hitPID: pid_t = 0
                AXUIElementGetPid(hit, &hitPID)
                let role = hit.string(kAXRoleAttribute) ?? ""
                // The window server's frontmost window at the point must be this app's too: AX
                // hit-testing skips other apps' floating bars that would swallow the click. A
                // raised window covering a whole screen is an overlay that lets clicks through
                // (ChatGPT's over the laptop: strip clicks there land), so it doesn't count.
                let screenFrames = ScreenReader.currentScreens().map(\.frame)
                let front = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).first { w in
                    guard let layer = (w[kCGWindowLayer as String] as? NSNumber)?.intValue, layer >= 0,
                          let b = w[kCGWindowBounds as String] as? [String: Any],
                          let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { return false }
                    if layer > 0, screenFrames.contains(r) { return false }
                    return r.contains(point)
                }
                let frontPID = (front?[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
                if hitPID == pid, frontPID == pid, [kAXWindowRole, kAXToolbarRole, kAXStaticTextRole].contains(role) {
                    return (windows[index], point)
                }
            }
        }
        return nil
    }

    private static func drag(from: CGPoint, to: CGPoint, escape: Bool, window: AXWindow) async {
        post(.mouseMoved, at: from)
        try? await Task.sleep(for: .milliseconds(120))
        post(.leftMouseDown, at: from)
        try? await Task.sleep(for: .milliseconds(120))
        let steps = 16
        for i in 1...steps {
            let t = CGFloat(i) / CGFloat(steps)
            post(.leftMouseDragged, at: CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
            try? await Task.sleep(for: .milliseconds(30))
            if i == steps / 2 {
                note("  mid-drag: window at \(rect(window.frame ?? .zero)), picker showing=\(pickerShowing())")
                if holdMidDrag {
                    try? await Task.sleep(for: .milliseconds(1200))
                    note("  after a 1.2 s hold: picker showing=\(pickerShowing())")
                }
            }
        }
        for wiggle in 0..<4 {   // hover, as a person does before letting go
            post(.leftMouseDragged, at: CGPoint(x: to.x + CGFloat(wiggle % 2), y: to.y))
            try? await Task.sleep(for: .milliseconds(100))
        }
        note("  before drop: picker showing=\(pickerShowing())")
        if escape {
            CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: true)?.post(tap: .cghidEventTap)
            CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: false)?.post(tap: .cghidEventTap)
            try? await Task.sleep(for: .milliseconds(200))
            note("  after Esc: picker showing=\(pickerShowing())")
        }
        post(.leftMouseUp, at: to)
    }

    private static func post(_ type: CGEventType, at point: CGPoint) {
        guard let event = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type,
                                  mouseCursorPosition: point, mouseButton: .left) else { return }
        event.flags = []
        event.post(tap: .cghidEventTap)
    }

    /// Whether this app's overlay panel is on screen.
    private static func pickerShowing() -> Bool {
        let me = ProcessInfo.processInfo.processIdentifier
        return (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).contains {
            ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == me && (($0[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0) > 0
        }
    }

    private static func rect(_ r: CGRect) -> String { "\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height))" }
}
#endif
