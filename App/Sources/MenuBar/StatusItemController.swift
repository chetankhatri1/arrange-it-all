import AppKit
import ArrangeCore

/// Owns the menu-bar icon and its menu. Feature items go above a separator,
/// followed by "Quit Arrange It All". Debug builds add a Debug submenu.
@MainActor
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private var featureItems: [NSMenuItem] = []
    #if DEBUG
    private lazy var debugOverlay = OverlayController()
    #endif

    override init() {
        super.init()
        statusItem.menu = menu
        setWarning(false)
        rebuildMenu()
    }

    func setMenuItems(_ items: [NSMenuItem]) {
        featureItems = items
        rebuildMenu()
    }

    /// Shows a warning triangle instead of the normal icon, e.g. while a permission is missing.
    func setWarning(_ warning: Bool) {
        let name = warning ? "exclamationmark.triangle" : "rectangle.grid.3x2"
        let description = warning ? "Arrange It All needs Accessibility permission" : "Arrange It All"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: description)
        image?.isTemplate = true
        statusItem.button?.image = image
        // A symbol missing on this macOS version would leave an empty, invisible item.
        statusItem.button?.title = image == nil ? (warning ? "⚠︎" : "⊞") : ""
    }

    /// Greys the icon out, e.g. while paused.
    func setDimmed(_ dimmed: Bool) {
        statusItem.button?.appearsDisabled = dimmed
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        for item in featureItems {
            menu.addItem(item)
        }
        if !featureItems.isEmpty {
            menu.addItem(.separator())
        }
        #if DEBUG
        menu.addItem(makeDebugMenu())
        menu.addItem(.separator())
        #endif
        let quit = NSMenuItem(title: "Quit Arrange It All", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.keyEquivalentModifierMask = .command
        menu.addItem(quit)
    }

    #if DEBUG
    private func makeDebugMenu() -> NSMenuItem {
        let submenu = NSMenu()
        for box in 1...6 {
            let snap = NSMenuItem(title: "Snap front window to 6-grid box \(box)", action: #selector(debugSnap(_:)), keyEquivalent: "")
            snap.target = self
            snap.tag = box
            submenu.addItem(snap)
        }
        submenu.addItem(.separator())
        let preview = NSMenuItem(title: "Preview strip (3 s)", action: #selector(debugPreview), keyEquivalent: "")
        preview.target = self
        submenu.addItem(preview)
        submenu.addItem(.separator())
        let dump = NSMenuItem(title: "Dump windows", action: #selector(debugDump), keyEquivalent: "")
        dump.target = self
        submenu.addItem(dump)
        let inventory = NSMenuItem(title: "Log inventory", action: #selector(debugInventory), keyEquivalent: "")
        inventory.target = self
        submenu.addItem(inventory)
        let item = NSMenuItem(title: "Debug", action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }

    @objc private func debugSnap(_ sender: NSMenuItem) {
        guard let window = AXWindow.focused(), let frame = window.frame else {
            NSLog("Debug snap: no focused standard window")
            return
        }
        let screens = ScreenReader.currentScreens()
        guard let screen = screenContaining(CGPoint(x: frame.midX, y: frame.midY), in: screens) ?? screens.first else { return }
        let layout = BuiltInLayouts.sixGrid
        let target = zoneFrame(layout.zones[sender.tag - 1], in: layout, on: screen.visibleFrame)
        WindowMover.move(window, to: target, within: screen.visibleFrame)
    }

    /// Writes the window dump and shows it in Finder.
    @objc private func debugDump() {
        if let url = WindowDump.write() {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    @objc private func debugInventory() {
        WindowInventory.logInventory()
    }

    /// Shows the strip on the screen under the mouse with the bottom-right 6-grid box
    /// hovered and previewed, then hides it after 3 seconds.
    @objc private func debugPreview() {
        let screens = ScreenReader.currentScreens()
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let mouse = CoordinateSpace.flip(NSEvent.mouseLocation, primaryScreenHeight: primaryHeight)
        guard let screen = screenContaining(mouse, in: screens) ?? screens.first else { return }
        let target = SnapTarget(layoutID: BuiltInLayouts.sixGrid.id, zoneIndex: 5, screenID: screen.id)
        debugOverlay.show(strip: makeStrip(layouts: BuiltInLayouts.all, on: screen), on: screen)
        debugOverlay.update(hovered: target, preview: targetFrame(for: target, screens: screens))
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            self?.debugOverlay.hide()
        }
    }
    #endif
}
