#if DEBUG
import AppKit
import ApplicationServices
import os

private let log = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "WindowDump")

/// Debug tool: writes everything macOS reports about windows (Accessibility per app, then the
/// window server's on-screen list) to a timestamped file. The file holds window titles and
/// stays on this Mac.
@MainActor
enum WindowDump {
    /// One line per element: role, subrole, title, description, frame and actions; children
    /// indented below, up to 8 levels and 60 children each.
    private static func describe(_ element: AXUIElement, depth: Int, into lines: inout [String]) {
        var names: CFArray?
        AXUIElementCopyActionNames(element, &names)
        let actions = (names as? [String])?.joined(separator: ",") ?? ""
        let origin = element.point(kAXPositionAttribute).map { "\(Int($0.x)),\(Int($0.y))" } ?? "?"
        let size = element.size(kAXSizeAttribute).map { "\(Int($0.width))x\(Int($0.height))" } ?? "?"
        let indent = String(repeating: "  ", count: depth)
        lines.append("\(indent)\(element.string(kAXRoleAttribute) ?? "-") sub=\(element.string(kAXSubroleAttribute) ?? "-") title=\"\(element.string(kAXTitleAttribute) ?? "")\" desc=\"\(element.string(kAXDescriptionAttribute) ?? "")\" id=\(element.string("AXIdentifier") ?? "-") frame=\(origin) \(size) actions=[\(actions)]")
        guard depth < 8 else { return }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let children = value as? [AXUIElement] else { return }
        for child in children.prefix(60) {
            describe(child, depth: depth + 1, into: &lines)
        }
    }

    @discardableResult
    static func write() -> URL? {
        var lines = ["# Accessibility windows, by app (regular apps, not this one)"]
        let selfPID = ProcessInfo.processInfo.processIdentifier
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app.processIdentifier != selfPID {
            let pid = app.processIdentifier
            lines.append("app pid=\(pid) bundle=\(app.bundleIdentifier ?? "-") name=\(app.localizedName ?? "-") hidden=\(app.isHidden)")
            var value: CFTypeRef?
            let error = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value)
            guard error == .success, let windows = value as? [AXUIElement] else {
                lines.append("  AXWindows read failed: AXError \(error.rawValue)")
                continue
            }
            if windows.isEmpty { lines.append("  (no AX windows)") }
            for (index, window) in windows.enumerated() {
                let origin = window.point(kAXPositionAttribute).map { "\(Int($0.x)),\(Int($0.y))" } ?? "?"
                let size = window.size(kAXSizeAttribute).map { "\(Int($0.width))x\(Int($0.height))" } ?? "?"
                lines.append("  [\(index)] role=\(window.string(kAXRoleAttribute) ?? "-") subrole=\(window.string(kAXSubroleAttribute) ?? "-") title=\"\(window.string(kAXTitleAttribute) ?? "")\" frame=\(origin) \(size) minimized=\(window.bool(kAXMinimizedAttribute).map(String.init) ?? "?") fullscreen=\(window.bool("AXFullScreen").map(String.init) ?? "?")")
            }
        }

        lines += ["", "# Stage Manager: the WindowManager process's Accessibility tree"]
        if let manager = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first {
            describe(AXUIElementCreateApplication(manager.processIdentifier), depth: 0, into: &lines)
        } else {
            lines.append("(WindowManager not running)")
        }

        lines += ["", "# On-screen windows from the window server (front to back)"]
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for entry in list {
            let bounds = (entry[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
            lines.append("pid=\(entry[kCGWindowOwnerPID as String] ?? "?") owner=\(entry[kCGWindowOwnerName as String] ?? "?") layer=\(entry[kCGWindowLayer as String] ?? "?") bounds=\(Int(bounds.minX)),\(Int(bounds.minY)) \(Int(bounds.width))x\(Int(bounds.height)) alpha=\(entry[kCGWindowAlpha as String] ?? "?") name=\(entry[kCGWindowName as String] ?? "(none)")")
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Arrange It All/debug", isDirectory: true)
        let url = directory.appendingPathComponent("windows-\(formatter.string(from: Date())).txt")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try lines.joined(separator: "\n").appending("\n").write(to: url, atomically: true, encoding: .utf8)
            log.notice("Window dump written to \(url.path, privacy: .public)")
            return url
        } catch {
            log.error("Window dump failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
#endif
