import AppKit

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let statusItem = StatusItemController()
        statusItemController = statusItem

        if !AccessibilityPermission.isTrusted {
            statusItem.setWarning(true)
            let grant = NSMenuItem(title: "Grant Accessibility Permission…", action: #selector(grantAccessibility), keyEquivalent: "")
            grant.target = self
            statusItem.setMenuItems([grant])
        }

        AccessibilityPermission.whenTrusted { [weak self] in
            self?.permissionGranted()
        }
    }

    /// Runs once the app may move windows. Later milestones start their features here.
    private func permissionGranted() {
        statusItemController?.setWarning(false)
        statusItemController?.setMenuItems([])
    }

    @objc private func grantAccessibility() {
        AccessibilityPermission.openSettings()
    }
}
