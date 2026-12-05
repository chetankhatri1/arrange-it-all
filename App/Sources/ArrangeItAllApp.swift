import AppKit
import ApplicationServices
import ArrangeCore
import os

private let log = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "App")

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?
    private let overlay = OverlayController()
    private lazy var dragCoordinator = DragCoordinator(overlay: overlay)
    private lazy var mouseMonitor = MouseMonitor { [weak self] event in
        self?.dragCoordinator.handle(event)
    }
    private let library = SavedLayoutLibrary(store: SavedLayoutStore(directory: SavedLayoutLibrary.defaultDirectory))
    private let saveLayoutWindow = SaveLayoutWindow()
    private lazy var pauseItem: NSMenuItem = {
        let item = NSMenuItem(title: "Pause Arrange It All", action: #selector(togglePause(_:)), keyEquivalent: "")
        item.target = self
        return item
    }()
    private var isTrusted = false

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

        library.onChange = { [weak self] in self?.rebuildMenu() }
        if case .recovered(let backup)? = library.reload() {
            showNotice("Couldn't read saved layouts. The file was kept as \(backup.lastPathComponent).")
        }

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
        isTrusted = true
        rebuildMenu()
        mouseMonitor.start()
        #if DEBUG
        // Lets the builder take a window dump without clicking: open --env ARRANGE_IT_ALL_DUMP=1 …
        if ProcessInfo.processInfo.environment["ARRANGE_IT_ALL_DUMP"] == "1" {
            WindowDump.write()
            WindowInventory.logInventory()
        }
        // Lets the builder exercise saving without the window: saves every captured window.
        if let name = ProcessInfo.processInfo.environment["ARRANGE_IT_ALL_SAVE_TEST"] {
            let inventory = WindowInventory.capture()
            let existing = library.layout(named: name)
            let layout = SavedLayoutLibrary.makeLayout(id: existing?.id ?? UUID(), name: name, windows: inventory.windows,
                                                       screens: ScreenReader.currentScreens())
            do {
                try library.upsert(layout)
                log.notice("Save test: saved \(layout.windows.count) windows; library has \(self.library.layouts.count) layouts")
            } catch {
                log.error("Save test failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        #endif
    }

    /// The feature part of the menu. Shown only once the app may move windows.
    private func rebuildMenu() {
        guard isTrusted else { return }
        let save = NSMenuItem(title: "Save Layout…", action: #selector(saveLayout), keyEquivalent: "")
        save.target = self
        statusItemController?.setMenuItems([save, .separator(), pauseItem])
    }

    @objc private func saveLayout() {
        // Capture first: showing the save window activates this app and changes window order.
        let inventory = WindowInventory.capture()
        let screens = ScreenReader.currentScreens()
        saveLayoutWindow.present(inventory: inventory, screens: screens, library: library)
    }

    /// Placeholder until the notice panel exists (Task 8).
    private func showNotice(_ text: String) {
        log.notice("Notice: \(text, privacy: .public)")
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
