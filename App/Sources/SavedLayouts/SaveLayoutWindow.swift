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
    /// activates this app, which changes focus and window order. `allDesktops` is what
    /// "Save All Desktops…" found; nil for "Save Layout…".
    func present(inventory: Inventory, screens: [ScreenInfo], library: SavedLayoutLibrary, allDesktops: AllDesktopsCapture? = nil) {
        window?.close()
        let captured = inventory.windows
        let names = ScreenReader.screenNames()
        let byDesktop = allDesktops?.desktops != nil
        let screenOrder = screens.map(\.id)

        var sections: [SaveLayoutView.Section] = []
        for (index, item) in captured.enumerated() {
            let sectionID = byDesktop ? "\(item.screen.id) \(item.desktop ?? 0)" : "all"
            if !sections.contains(where: { $0.id == sectionID }) {
                let title = byDesktop ? "\(names[item.screen.id] ?? "Screen") · Desktop \(item.desktop ?? 0)" : nil
                sections.append(SaveLayoutView.Section(id: sectionID, title: title, groups: []))
            }
            let at = sections.firstIndex { $0.id == sectionID }!
            let title = item.title.isEmpty ? "Untitled" : item.title
            let row = SaveLayoutView.Row(id: index, label: item.isMinimized ? "\(title) (minimised)" : title)
            let groupID = item.inStrip ? item.bundleID + " strip" : item.bundleID
            if let group = sections[at].groups.firstIndex(where: { $0.id == groupID }) {
                sections[at].groups[group].rows.append(row)
            } else {
                sections[at].groups.append(SaveLayoutView.AppGroup(id: groupID, appName: item.app.name, inStrip: item.inStrip, rows: [row]))
            }
        }
        // Screens in display order, then desktops from the left.
        func order(_ section: SaveLayoutView.Section) -> (Int, Int) {
            let parts = section.id.split(separator: " ")
            return (screenOrder.firstIndex(of: String(parts.first ?? "")) ?? Int.max, Int(parts.last ?? "") ?? 0)
        }
        if byDesktop { sections.sort { order($0) < order($1) } }

        var notes: [String] = []
        if let sweep = allDesktops?.sweep {
            if sweep.stopped != nil {
                let missed = screens.compactMap { screen -> String? in
                    let name = names[screen.id] ?? "a screen"
                    guard let result = sweep.screens.first(where: { $0.screenID == screen.id }) else { return "\(name) (not visited)" }
                    guard result == sweep.screens.last else { return nil }
                    let visited = result.visited.map(String.init).joined(separator: ", ")
                    return result.visited.isEmpty ? "\(name) (not visited)" : "\(name) (only desktop\(result.visited.count == 1 ? "" : "s") \(visited))"
                }
                let why = sweep.stopped == .userTookOver ? "the mouse or keyboard was used" : "a desktop switch didn't go as expected"
                notes.append("Stopped before every desktop was visited, because \(why). Not saved: \(missed.joined(separator: "; ")).")
            } else if allDesktops?.desktops == nil {
                notes.append("Only this desktop was found. If you have more, check that Mission Control's \"Move left a space\" and \"Move right a space\" shortcuts are on.")
            }
        }

        let view = SaveLayoutView(
            sections: sections,
            unreadableApps: inventory.unreadableApps,
            stageManagerOn: StageManager.isOn,
            allDesktops: byDesktop,
            notes: notes,
            onCancel: { [weak self] in self?.window?.close() },
            onSave: { [weak self] name, ids in
                self?.save(name: name, windows: ids.sorted().map { captured[$0] }, screens: screens, library: library,
                           desktops: allDesktops?.desktops)
            }
        )
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = byDesktop ? "Save All Desktops" : "Save Layout"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        self.window = window

        NSApp.activate()
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    private func save(name: String, windows: [CapturedWindow], screens: [ScreenInfo], library: SavedLayoutLibrary,
                      desktops: [SavedScreenDesktops]?) {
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
        let layout = SavedLayoutLibrary.makeLayout(id: existing?.id ?? UUID(), name: trimmed, windows: windows, screens: screens,
                                                   desktops: desktops)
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
