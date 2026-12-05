import AppKit
import ArrangeCore

/// Owns the menu-bar icon and its menu. Feature items go above a separator,
/// followed by "Quit Arrange It All". Debug builds add a Debug submenu.
@MainActor
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private var featureItems: [NSMenuItem] = []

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
        let name = warning ? "exclamationmark.triangle" : "rectangle.split.3x2"
        let description = warning ? "Arrange It All needs Accessibility permission" : "Arrange It All"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: description)
        image?.isTemplate = true
        statusItem.button?.image = image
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
        WindowMover.move(window, to: target)
    }
    #endif
}
