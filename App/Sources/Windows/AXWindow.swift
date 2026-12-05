import AppKit
import ApplicationServices
import os

private let log = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "AXWindow")

/// A standard window of another app, reached through the Accessibility API.
/// Coordinates are global top-left (the Accessibility space).
struct AXWindow {
    let element: AXUIElement
    let pid: pid_t

    /// The standard window under `point`, if any. Never one of this app's own windows.
    static func at(_ point: CGPoint) -> AXWindow? {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success,
              let hit
        else { return nil }
        if hit.string(kAXRoleAttribute) == kAXWindowRole {
            return standard(hit)
        }
        return hit.element(kAXWindowAttribute).flatMap(standard)
    }

    /// The focused window of the frontmost app, if it is a standard window.
    static func focused() -> AXWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return AXUIElementCreateApplication(app.processIdentifier)
            .element(kAXFocusedWindowAttribute)
            .flatMap(standard)
    }

    /// The app's standard windows, in its Accessibility order. Empty if they can't be read.
    static func windows(ofPID pid: pid_t) -> [AXWindow] {
        windowList(ofPID: pid) ?? []
    }

    /// The app's standard windows, or nil if the app didn't answer (as opposed to having none).
    static func windowList(ofPID pid: pid_t) -> [AXWindow]? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value)
        switch error {
        case .success:
            return (value as? [AXUIElement] ?? []).compactMap(standard)
        case .noValue:
            return []
        default:
            log.error("Reading windows of pid \(pid) failed: AXError \(error.rawValue)")
            return nil
        }
    }

    var title: String { element.string(kAXTitleAttribute) ?? "" }
    var isMinimized: Bool { element.bool(kAXMinimizedAttribute) ?? false }
    var isFullScreen: Bool { element.bool("AXFullScreen") ?? false }

    func setMinimized(_ minimized: Bool) {
        let error = AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, minimized ? kCFBooleanTrue : kCFBooleanFalse)
        if error != .success {
            log.error("Setting AXMinimized failed: AXError \(error.rawValue)")
        }
    }

    var frame: CGRect? {
        guard let origin = element.point(kAXPositionAttribute),
              let size = element.size(kAXSizeAttribute)
        else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private static func standard(_ window: AXUIElement) -> AXWindow? {
        guard window.string(kAXSubroleAttribute) == kAXStandardWindowSubrole else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success,
              pid != ProcessInfo.processInfo.processIdentifier
        else { return nil }
        return AXWindow(element: window, pid: pid)
    }
}

// MARK: - Attribute helpers

extension AXUIElement {
    func string(_ attribute: String) -> String? {
        copyValue(attribute) as? String
    }

    func bool(_ attribute: String) -> Bool? {
        (copyValue(attribute) as? NSNumber)?.boolValue
    }

    func element(_ attribute: String) -> AXUIElement? {
        guard let value = copyValue(attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    func point(_ attribute: String) -> CGPoint? {
        guard let value = axValue(attribute) else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(value, .cgPoint, &point) ? point : nil
    }

    func size(_ attribute: String) -> CGSize? {
        guard let value = axValue(attribute) else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(value, .cgSize, &size) ? size : nil
    }

    private func copyValue(_ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    private func axValue(_ attribute: String) -> AXValue? {
        guard let value = copyValue(attribute), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return (value as! AXValue)
    }
}
