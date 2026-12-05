import AppKit
import ApplicationServices
import os

private let log = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "Accessibility")

/// macOS only lets an app move other apps' windows once the user allows it under
/// System Settings → Privacy & Security → Accessibility.
enum AccessibilityPermission {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Asks macOS for the permission. This adds the app to the Accessibility list (a plain
    /// `AXIsProcessTrusted()` check never does), shows macOS's own prompt the first time,
    /// and opens the Accessibility settings page so the user only has to switch it on.
    static func request() {
        // "AXTrustedCheckOptionPrompt" is the value of kAXTrustedCheckOptionPrompt, spelled out
        // because that global is not concurrency-safe to read under Swift 6.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        openSettings()
    }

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
            log.notice("Accessibility: trusted at launch")
            action()
            return
        }
        log.notice("Accessibility: not trusted at launch; waiting for the user to allow it")
        Task { @MainActor in
            while !isTrusted {
                try? await Task.sleep(for: .seconds(2))
            }
            log.notice("Accessibility: permission granted")
            action()
        }
    }
}
