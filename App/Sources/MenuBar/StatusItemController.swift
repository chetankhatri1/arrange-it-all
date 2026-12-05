import AppKit

/// Owns the menu-bar icon and its menu. Feature items go above a separator,
/// followed by "Quit Arrange It All".
@MainActor
final class StatusItemController {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private var featureItems: [NSMenuItem] = []

    init() {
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
        let quit = NSMenuItem(title: "Quit Arrange It All", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.keyEquivalentModifierMask = .command
        menu.addItem(quit)
    }
}
