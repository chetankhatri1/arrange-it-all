import AppKit
import ArrangeCore
import SwiftUI

/// The Save Layout window. Unlike the drag overlay it takes focus, so the name can be typed.
@MainActor
final class SaveLayoutWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    #if DEBUG
    func closeForTesting() { window?.close() }
    #endif

    /// `inventory` and `screens` must be captured before this is called: showing the window
    /// activates this app, which changes focus and window order.
    func present(inventory: Inventory, screens: [ScreenInfo], library: SavedLayoutLibrary) {
        window?.close()
        let captured = inventory.windows

        var groups: [SaveLayoutView.AppGroup] = []
        for (index, item) in captured.enumerated() {
            let title = item.title.isEmpty ? "Untitled" : item.title
            let row = SaveLayoutView.Row(id: index, label: item.isMinimized ? "\(title) (minimised)" : title)
            let groupID = item.inStrip ? item.bundleID + " strip" : item.bundleID
            if let at = groups.firstIndex(where: { $0.id == groupID }) {
                groups[at].rows.append(row)
            } else {
                groups.append(SaveLayoutView.AppGroup(id: groupID, appName: item.app.name, inStrip: item.inStrip, rows: [row]))
            }
        }

        let view = SaveLayoutView(
            groups: groups,
            unreadableApps: inventory.unreadableApps,
            stageManagerOn: StageManager.isOn,
            onCancel: { [weak self] in self?.window?.close() },
            onSave: { [weak self] name, ids in
                self?.save(name: name, windows: ids.sorted().map { captured[$0] }, screens: screens, library: library)
            }
        )
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = "Save Layout"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        self.window = window

        NSApp.activate()
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    private func save(name: String, windows: [CapturedWindow], screens: [ScreenInfo], library: SavedLayoutLibrary) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let existing = library.layout(named: trimmed)
        if let existing {
            let alert = NSAlert()
            alert.messageText = "Replace “\(existing.name)”?"
            alert.informativeText = "A saved layout with this name already exists."
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let layout = SavedLayoutLibrary.makeLayout(id: existing?.id ?? UUID(), name: trimmed, windows: windows, screens: screens)
        do {
            try library.upsert(layout)
            window?.close()
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't save the layout"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }
}
