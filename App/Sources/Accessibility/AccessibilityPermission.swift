import AppKit
import ApplicationServices

/// macOS only lets an app move other apps' windows once the user allows it under
/// System Settings → Privacy & Security → Accessibility.
enum AccessibilityPermission {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func openSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    /// Runs `action` now if the app is trusted; otherwise checks every 2 seconds and runs it
    /// once, as soon as the permission is granted. Polling stops at that point.
    @MainActor
    static func whenTrusted(_ action: @escaping @MainActor () -> Void) {
        if isTrusted {
            action()
            return
        }
        Task { @MainActor in
            while !isTrusted {
                try? await Task.sleep(for: .seconds(2))
            }
            action()
        }
    }
}
