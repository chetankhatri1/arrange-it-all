import AppKit
import ApplicationServices
import os

private let log = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "StageManager")

/// Stage Manager, as far as public calls reach: whether it is on, and its side strip, which the
/// WindowManager process exposes to Accessibility as a list (`sm.strip`) with one button per
/// set. Each button can bring its set to the stage (AXPress) or add it to the current stage
/// (AXAddToStage, like Shift-clicking a thumbnail). These actions are undocumented and could
/// change in a macOS update; callers carry on without them.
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
            children(of: strip)
                .filter { $0.string(kAXRoleAttribute) == kAXButtonRole }
                .map { button in
                    var value: CFTypeRef?
                    AXUIElementCopyAttributeValue(button, "AXWindowsIDs" as CFString, &value)
                    let ids = (value as? [NSNumber])?.map(\.intValue) ?? []
                    let frame = button.point(kAXPositionAttribute).flatMap { origin in
                        button.size(kAXSizeAttribute).map { CGRect(origin: origin, size: $0) }
                    }
                    return Entry(element: button, title: button.string(kAXTitleAttribute) ?? "", windowIDs: ids, frame: frame)
                }
        }
    }

    /// Makes this set the stage; the sets on stage now go to the strip.
    static func bringToStage(_ entry: Entry) {
        perform(kAXPressAction, on: entry)
    }

    /// Adds this set to the current stage.
    static func addToStage(_ entry: Entry) {
        perform("AXAddToStage", on: entry)
    }

    private static func perform(_ action: String, on entry: Entry) {
        let error = AXUIElementPerformAction(entry.element, action as CFString)
        if error != .success {
            log.error("\(action, privacy: .public) on a strip entry failed: AXError \(error.rawValue)")
        }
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
