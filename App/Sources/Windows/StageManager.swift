import AppKit
import ApplicationServices
import ArrangeCore
import os

private let log = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "StageManager")

/// Stage Manager, as far as public calls reach: whether it is on, and its side strip, which the
/// WindowManager process exposes to Accessibility as a list (`sm.strip`, one per display) with
/// one button per set, listing the set's windows (`AXWindowsIDs`). The buttons' own actions do
/// nothing, so the strip is clicked with synthetic mouse events. All of this is undocumented and
/// could change in a macOS update; callers check the result and carry on without it.
@MainActor
enum StageManager {
    private static let domain = "com.apple.WindowManager" as CFString

    static var isOn: Bool {
        CFPreferencesAppSynchronize(domain)
        return (CFPreferencesCopyAppValue("GloballyEnabled" as CFString, domain) as? NSNumber)?.boolValue ?? false
    }

    struct Entry {
        let element: AXUIElement
        /// The title of the set's front window, sometimes shortened in the middle with "…".
        let title: String
        /// The window-server numbers of the set's windows (`AXWindowsIDs`), empty if unreadable.
        let windowIDs: [Int]
        /// Where the thumbnail is, in global top-left coordinates; off-screen while the strip is tucked away.
        let frame: CGRect?
        /// The frame of the strip's Stage Manager space (`sm.space`): the display the strip belongs to.
        let spaceFrame: CGRect?
    }

    /// Every strip's entries, across all displays (each display has its own stage and strip).
    static func stripEntries() -> [Entry] {
        guard let manager = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first else {
            return []
        }
        var strips: [AXUIElement] = []
        collect(AXUIElementCreateApplication(manager.processIdentifier), identifier: "sm.strip", depth: 0, into: &strips)
        if strips.isEmpty { log.notice("Stage Manager strip not found") }
        return strips.flatMap { strip in
            var parent: CFTypeRef?
            AXUIElementCopyAttributeValue(strip, kAXParentAttribute as CFString, &parent)
            let space = parent.flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
            let spaceFrame = space.flatMap { group in
                group.point(kAXPositionAttribute).flatMap { origin in group.size(kAXSizeAttribute).map { CGRect(origin: origin, size: $0) } }
            }
            return children(of: strip)
                .filter { $0.string(kAXRoleAttribute) == kAXButtonRole }
                .map { button in
                    var value: CFTypeRef?
                    AXUIElementCopyAttributeValue(button, "AXWindowsIDs" as CFString, &value)
                    let ids = (value as? [NSNumber])?.map(\.intValue) ?? []
                    let frame = button.point(kAXPositionAttribute).flatMap { origin in
                        button.size(kAXSizeAttribute).map { CGRect(origin: origin, size: $0) }
                    }
                    return Entry(element: button, title: button.string(kAXTitleAttribute) ?? "", windowIDs: ids, frame: frame,
                                 spaceFrame: spaceFrame)
                }
        }
    }

    /// The entries as the restore plans with them: each window's owning pid, from the window server.
    static func plannable(_ entries: [Entry]) -> [StripEntry] {
        let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        var owners: [Int: Int32] = [:]
        for window in all {
            if let number = (window[kCGWindowNumber as String] as? NSNumber)?.intValue,
               let pid = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value {
                owners[number] = pid
            }
        }
        return entries.map { entry in
            let known = entry.windowIDs.filter { owners[$0] != nil }
            return StripEntry(windowIDs: known, ownerPIDs: known.map { owners[$0]! })
        }
    }

    enum ClickOutcome: Equatable {
        case clicked
        /// The strip stayed tucked away, or the entry went.
        case entryNotShown
        /// Something other than this entry was under the click point; nothing was clicked.
        case wrongTarget
        /// Someone is using the mouse: the pointer isn't where this restore left it, or a button
        /// is down. Nothing was clicked.
        case pointerMoved
    }

    /// Where the pointer is now. A restore notes it once and passes it to every click.
    static func pointerLocation() -> CGPoint { pointer() }

    /// Clicks a strip entry the way a person would, since its Accessibility actions do nothing
    /// (measured, see the spike notes): a click makes the set the stage, a Shift-click adds its
    /// front window to the stage. A tucked-away strip is revealed by sliding the pointer to the
    /// display's left edge. Nothing is clicked unless the entry itself is under the click point,
    /// no mouse button is down, and the pointer is where this code left it: at `home`, the
    /// position the restore noted before its first click, so moving the mouse between two clicks
    /// counts too. The pointer goes back to `home`, unless someone moved it.
    static func click(_ entry: Entry, shift: Bool, home: CGPoint) async -> ClickOutcome {
        var expected = home
        func moveTo(_ point: CGPoint) {
            post(.mouseMoved, at: point, shift: false)
            expected = point
        }
        // Someone else is using the mouse: the pointer isn't where this code left it, or (before
        // our own mouseDown only) a button is down.
        func userMoved(checkButtons: Bool = true) -> Bool {
            let now = pointer()
            return abs(now.x - expected.x) > 2 || abs(now.y - expected.y) > 2
                || (checkButtons && NSEvent.pressedMouseButtons != 0)
        }
        if userMoved() { return .pointerMoved }
        var postedShift = false
        defer {
            // Synthetic events built from the system's event state have carried a Shift over
            // (measured once, before flags were set explicitly), so clear Shift after a Shift-click.
            if postedShift { clearModifiers() }
            // Position only: the button state may not have caught up with our own mouseUp yet.
            if !userMoved(checkButtons: false) { post(.mouseMoved, at: home, shift: false) }
        }

        let screens = ScreenReader.currentScreens()
        func onScreen(_ frame: CGRect) -> Bool {
            screens.contains { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }
        }
        func current() -> Entry? { stripEntries().first { $0.windowIDs == entry.windowIDs } }

        guard var target = current(), var frame = target.frame else { return .entryNotShown }
        // The strip can claim to be showing while a window covers it: only what's under the
        // point counts. Covered or tucked away, it's revealed from the display's left edge.
        if !onScreen(frame) || !isEntry(target.element, at: CGPoint(x: frame.midX, y: frame.midY)) {
            guard let screen = display(of: target, in: screens) else { return .entryNotShown }
            for step in stride(from: 80.0, through: 0.0, by: -8.0) {
                if userMoved() { return .pointerMoved }
                moveTo(CGPoint(x: screen.frame.minX + step, y: frame.midY))
                try? await Task.sleep(for: .milliseconds(20))
            }
            var shown = false
            for tick in 0..<15 {
                if userMoved() { return .pointerMoved }
                moveTo(CGPoint(x: screen.frame.minX, y: frame.midY + Double(tick % 2)))
                try? await Task.sleep(for: .milliseconds(100))
                if let again = current(), let againFrame = again.frame, onScreen(againFrame),
                   isEntry(again.element, at: CGPoint(x: againFrame.midX, y: againFrame.midY)) {
                    target = again
                    frame = againFrame
                    shown = true
                    break
                }
            }
            guard shown else { return .entryNotShown }
        }

        let point = CGPoint(x: frame.midX, y: frame.midY)
        if userMoved() { return .pointerMoved }
        moveTo(point)
        try? await Task.sleep(for: .milliseconds(150))
        if userMoved() { return .pointerMoved }
        guard isEntry(target.element, at: point) else {
            log.error("Stage Manager: something other than the strip entry is under the click point; not clicking")
            return .wrongTarget
        }
        if userMoved() { return .pointerMoved }   // the hit test takes a moment
        postedShift = shift
        post(.leftMouseDown, at: point, shift: shift)
        try? await Task.sleep(for: .milliseconds(50))
        post(.leftMouseUp, at: point, shift: shift)
        try? await Task.sleep(for: .milliseconds(100))
        return .clicked
    }

    /// The display whose strip holds this entry: the one it's on, or, while the strip is tucked
    /// away, the one whose left edge it sits beyond.
    static func display(of entry: Entry, in screens: [ScreenInfo]) -> ScreenInfo? {
        // The strip's own space says which display it is on; a tucked-away entry's position
        // can fall inside the display to its left.
        if let space = entry.spaceFrame, let screen = screens.first(where: { $0.frame.contains(CGPoint(x: space.midX, y: space.midY)) }) {
            return screen
        }
        guard let frame = entry.frame else { return nil }
        let centre = CGPoint(x: frame.midX, y: frame.midY)
        return screens.first { $0.frame.contains(centre) }
            ?? screens.filter { $0.frame.minY <= centre.y && centre.y < $0.frame.maxY && $0.frame.minX > frame.minX }
                .min { $0.frame.minX < $1.frame.minX }
    }

    /// True if the Accessibility element at `point` is `entry` or inside it.
    private static func isEntry(_ entry: AXUIElement, at point: CGPoint) -> Bool {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success,
              var element = hit else { return false }
        for _ in 0..<4 {
            if CFEqual(element, entry) { return true }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parent) == .success,
                  let next = parent, CFGetTypeID(next) == AXUIElementGetTypeID() else { return false }
            element = next as! AXUIElement
        }
        return false
    }

    private static func pointer() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    private static func clearModifiers() {
        guard let event = CGEvent(source: CGEventSource(stateID: .hidSystemState)) else { return }
        event.type = .flagsChanged
        event.flags = []
        event.post(tap: .cghidEventTap)
    }

    private static func post(_ type: CGEventType, at point: CGPoint, shift: Bool) {
        guard let event = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type,
                                  mouseCursorPosition: point, mouseButton: .left) else { return }
        event.flags = shift ? .maskShift : []
        event.post(tap: .cghidEventTap)
    }

    private static func collect(_ element: AXUIElement, identifier: String, depth: Int, into found: inout [AXUIElement]) {
        if element.string("AXIdentifier") == identifier {
            found.append(element)
            return
        }
        guard depth < 4 else { return }
        for child in children(of: element) {
            collect(child, identifier: identifier, depth: depth + 1, into: &found)
        }
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }
}
