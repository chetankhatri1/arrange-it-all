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
