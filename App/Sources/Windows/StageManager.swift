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
    }

    static func stripEntries() -> [Entry] {
        guard let manager = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first,
              let strip = find(AXUIElementCreateApplication(manager.processIdentifier), identifier: "sm.strip", depth: 0)
        else {
            log.notice("Stage Manager strip not found")
            return []
        }
        return children(of: strip)
            .filter { $0.string(kAXRoleAttribute) == kAXButtonRole }
            .map { Entry(element: $0, title: $0.string(kAXTitleAttribute) ?? "") }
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

    private static func find(_ element: AXUIElement, identifier: String, depth: Int) -> AXUIElement? {
        if element.string("AXIdentifier") == identifier { return element }
        guard depth < 4 else { return nil }
        for child in children(of: element) {
            if let found = find(child, identifier: identifier, depth: depth + 1) { return found }
        }
        return nil
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }
}
