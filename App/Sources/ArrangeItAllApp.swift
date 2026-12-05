import AppKit
import ApplicationServices

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?
    private let overlay = OverlayController()
    private lazy var dragCoordinator = DragCoordinator(overlay: overlay)
    private lazy var mouseMonitor = MouseMonitor { [weak self] event in
        self?.dragCoordinator.handle(event)
    }

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A hung app must not freeze dragging for the system default of ~6 s per call.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1.0)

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

    /// Runs once the app may move windows: starts the drag picker.
    private func permissionGranted() {
        statusItemController?.setWarning(false)
        let pause = NSMenuItem(title: "Pause Arrange It All", action: #selector(togglePause(_:)), keyEquivalent: "")
        pause.target = self
        statusItemController?.setMenuItems([pause])
        mouseMonitor.start()
        #if DEBUG
        // Lets the builder take a window dump without clicking: open --env ARRANGE_IT_ALL_DUMP=1 …
        if ProcessInfo.processInfo.environment["ARRANGE_IT_ALL_DUMP"] == "1" {
            WindowDump.write()
            WindowInventory.logInventory()
        }
        #endif
    }

    @objc private func togglePause(_ sender: NSMenuItem) {
        dragCoordinator.isEnabled.toggle()
        let paused = !dragCoordinator.isEnabled
        sender.state = paused ? .on : .off
        statusItemController?.setDimmed(paused)
    }

    @objc private func grantAccessibility() {
        AccessibilityPermission.request()
    }
}
