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
    private let restorer = LayoutRestorer()
    private lazy var notice = NoticePanel()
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
        // Debug experiment on Stage Manager's strip: ARRANGE_IT_ALL_STAGE_PROBE=<steps>, see StageProbe
        if let spec = ProcessInfo.processInfo.environment["ARRANGE_IT_ALL_STAGE_PROBE"] {
            StageProbe.restore = { [weak self] name in
                guard let self, let layout = self.library.layout(named: name) else { return "no layout named \(name)" }
                guard let result = await self.restorer.restore(layout) else { return "restore returned nothing" }
                return self.noticeText(result, layoutName: layout.name) ?? "restored \(layout.name): everything placed"
            }
            Task { await StageProbe.run(spec) }
        }
        // Lets the builder exercise saving without the window: saves what the window ticks at first
        // (everything but windows in Stage Manager's strip), optionally only some apps:
        // ARRANGE_IT_ALL_SAVE_TEST=<name>[|App,App…[|<screen index>[|App,App… whose strip windows to add]]]
        if let spec = ProcessInfo.processInfo.environment["ARRANGE_IT_ALL_SAVE_TEST"] {
            let parts = spec.split(separator: "|").map(String.init)
            let name = parts[0]
            let apps = parts.count > 1 && !parts[1].isEmpty ? Set(parts[1].split(separator: ",").map(String.init)) : nil
            let screenID = parts.count > 2 ? Int(parts[2]).flatMap { i in ScreenReader.currentScreens().indices.contains(i) ? ScreenReader.currentScreens()[i].id : nil } : nil
            let stripApps = parts.count > 3 ? Set(parts[3].split(separator: ",").map(String.init)) : []
            let inventory = WindowInventory.capture()
            let chosen = inventory.windows.filter { window in
                (window.inStrip ? stripApps.contains(window.app.name) : (apps?.contains(window.app.name) ?? true))
                    && (screenID.map { window.screen.id == $0 } ?? true)
            }
            let existing = library.layout(named: name)
            let layout = SavedLayoutLibrary.makeLayout(id: existing?.id ?? UUID(), name: name, windows: chosen,
                                                       screens: ScreenReader.currentScreens())
            do {
                try library.upsert(layout)
                log.notice("Save test: saved \(layout.windows.count) windows; library has \(self.library.layouts.count) layouts")
            } catch {
                log.error("Save test failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        // Real title-bar drags through the drag picker: ARRANGE_IT_ALL_DRAG_TEST=<steps>, see DragTest
        if let spec = ProcessInfo.processInfo.environment["ARRANGE_IT_ALL_DRAG_TEST"] {
            DragTest.setPickerEnabled = { [weak self] in self?.dragCoordinator.isEnabled = $0 }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                await DragTest.run(spec)
            }
        }
        // Opens the Save window as the menu does, logs what it shows, and closes it:
        // ARRANGE_IT_ALL_SHOW_SAVE=1 for Save Layout…, =all for Save All Desktops… (sweeps first).
        if let mode = ProcessInfo.processInfo.environment["ARRANGE_IT_ALL_SHOW_SAVE"], mode == "1" || mode == "all" {
            Task { @MainActor [weak self] in
                guard let self else { return }
                if mode == "all" {
                    try? await Task.sleep(for: .seconds(1))
                    let capture = await WindowInventory.captureAllDesktops()
                    self.saveLayoutWindow.present(inventory: capture.inventory, screens: ScreenReader.currentScreens(),
                                                  library: self.library, allDesktops: capture)
                } else {
                    self.saveLayoutWindow.present(inventory: WindowInventory.capture(), screens: ScreenReader.currentScreens(), library: self.library)
                }
                try? await Task.sleep(for: .seconds(2))
                // Headings and app names as they are; each checkbox as ☑/☐ (window titles left out).
                var lines: [String] = []
                func walk(_ element: AXUIElement, depth: Int) {
                    guard depth < 25 else { return }
                    let role = element.string(kAXRoleAttribute) ?? ""
                    if role == kAXStaticTextRole, let text = element.string(kAXValueAttribute) { lines.append(text) }
                    if role == kAXCheckBoxRole {
                        var value: CFTypeRef?
                        AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value)
                        lines.append((value as? NSNumber)?.boolValue == true ? "  ☑" : "  ☐")
                    }
                    var children: CFTypeRef?
                    AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
                    for child in (children as? [AXUIElement]) ?? [] { walk(child, depth: depth + 1) }
                }
                walk(AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier), depth: 0)
                log.notice("Save window: \(lines.joined(separator: " | "), privacy: .public)")
                try? await Task.sleep(for: .seconds(1))
                self.saveLayoutWindow.closeForTesting()
            }
        }

        // Saves everything "Save All Desktops…" ticks at first (all but strip windows), from every
        // desktop: ARRANGE_IT_ALL_SAVE_ALL_TEST=<name>
        if let name = ProcessInfo.processInfo.environment["ARRANGE_IT_ALL_SAVE_ALL_TEST"] {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                let capture = await WindowInventory.captureAllDesktops()
                guard let self else { return }
                let chosen = capture.inventory.windows.filter { !$0.inStrip }
                let existing = self.library.layout(named: name)
                let layout = SavedLayoutLibrary.makeLayout(id: existing?.id ?? UUID(), name: name, windows: chosen,
                                                           screens: ScreenReader.currentScreens(), desktops: capture.desktops)
                do {
                    try self.library.upsert(layout)
                    log.notice("Save all test: saved \(layout.windows.count) windows, stopped=\(String(describing: capture.sweep.stopped), privacy: .public), desktops=\(String(describing: layout.desktops), privacy: .public)")
                } catch {
                    log.error("Save all test failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }

        // Sweeps every desktop of every screen, logging what each shows: ARRANGE_IT_ALL_SWEEP_TEST=<ms>.
        // With ms > 0 the pointer is nudged that long into the sweep, as if someone moved the mouse.
        if let spec = ProcessInfo.processInfo.environment["ARRANGE_IT_ALL_SWEEP_TEST"] {
            let nudgeAfter = Int(spec).flatMap { $0 > 0 ? $0 : nil }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                if let nudgeAfter { Self.nudgePointer(after: nudgeAfter) }
                let clock = ContinuousClock()
                let started = clock.now
                let result = await DesktopSweeper.sweep(screens: ScreenReader.currentScreens()) { screen, position in
                    let apps = Set(WindowInventory.capture().windows.filter { !$0.inStrip && $0.screen.id == screen.id }.map(\.app.name)).sorted()
                    log.notice("Sweep test: \(screen.id.prefix(8), privacy: .public) desktop \(position): \(apps, privacy: .public)")
                    return true
                }
                let elapsed = clock.now - started
                log.notice("Sweep test: done in \(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000) ms: \(String(describing: result), privacy: .public)")
            }
        }

        // Runs the menu's restore for a saved layout: ARRANGE_IT_ALL_RESTORE_TEST=<name>[|<ms>]; with <ms>,
        // the pointer is nudged that long into the restore, as if someone moved the mouse.
        if let spec = ProcessInfo.processInfo.environment["ARRANGE_IT_ALL_RESTORE_TEST"],
           let layout = library.layout(named: String(spec.split(separator: "|")[0])) {
            let nudgeAfter = spec.split(separator: "|").dropFirst().first.flatMap { Int($0) }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                if let nudgeAfter { Self.nudgePointer(after: nudgeAfter) }
                guard let self, let result = await self.restorer.restore(layout) else { return }
                log.notice("Restore test: done")
                if let text = self.noticeText(result, layoutName: layout.name) { self.showNotice(text) }
            }
        }
        #endif
    }

    #if DEBUG
    /// Moves the pointer by +60,+60 after `ms`, as if someone moved the mouse.
    private static func nudgePointer(after ms: Int) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(ms))
            let at = CGEvent(source: nil)?.location ?? .zero
            let target = CGPoint(x: at.x + 60, y: at.y + 60)
            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: target, mouseButton: .left)?.post(tap: .cghidEventTap)
            log.notice("Test: nudged the pointer from \(Int(at.x)),\(Int(at.y)) to \(Int(target.x)),\(Int(target.y))")
        }
    }
    #endif

    /// The feature part of the menu: saved layouts, Save Layout…, Delete ▸, Pause.
    /// Shown only once the app may move windows; rebuilt whenever the library changes.
    private func rebuildMenu() {
        guard isTrusted else { return }
        var items: [NSMenuItem] = []
        if library.layouts.isEmpty {
            items.append(NSMenuItem(title: "No saved layouts", action: nil, keyEquivalent: ""))
        } else {
            for layout in library.layouts {
                let item = NSMenuItem(title: layout.name, action: #selector(restoreLayout(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = layout.id
                items.append(item)
            }
        }

        let save = NSMenuItem(title: "Save Layout…", action: #selector(saveLayout), keyEquivalent: "")
        save.target = self
        items.append(save)
        let saveAll = NSMenuItem(title: "Save All Desktops…", action: #selector(saveAllDesktops), keyEquivalent: "")
        saveAll.target = self
        items.append(saveAll)

        if !library.layouts.isEmpty {
            let submenu = NSMenu()
            for layout in library.layouts {
                let item = NSMenuItem(title: layout.name, action: #selector(deleteLayout(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = layout.id
                submenu.addItem(item)
            }
            let delete = NSMenuItem(title: "Delete Saved Layout", action: nil, keyEquivalent: "")
            delete.submenu = submenu
            items.append(delete)
        }

        items += [.separator(), pauseItem]
        statusItemController?.setMenuItems(items)
    }

    private func layout(for item: NSMenuItem) -> SavedLayout? {
        guard let id = item.representedObject as? UUID else { return nil }
        return library.layouts.first { $0.id == id }
    }

    /// Works while paused: Pause stops automatic behaviour, and this is a deliberate request.
    @objc private func restoreLayout(_ sender: NSMenuItem) {
        guard let layout = layout(for: sender) else { return }
        Task { @MainActor [weak self] in
            guard let self, let result = await self.restorer.restore(layout) else { return }
            if let text = self.noticeText(result, layoutName: layout.name) {
                self.showNotice(text)
            }
        }
    }

    /// The notice after a restore: nil when everything was restored.
    private func noticeText(_ result: LayoutRestorer.Result, layoutName: String) -> String? {
        switch result {
        case .oneDesktop(let plan): restoreSummary(plan, layoutName: layoutName)
        case .allDesktops(let outcome): allDesktopsSummary(outcome, layoutName: layoutName, screenNames: ScreenReader.screenNames())
        }
    }

    @objc private func deleteLayout(_ sender: NSMenuItem) {
        guard let layout = layout(for: sender) else { return }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Delete “\(layout.name)”?"
        alert.informativeText = "This can't be undone."
        alert.addButton(withTitle: "Delete").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try library.delete(id: layout.id)
        } catch {
            let failure = NSAlert()
            failure.messageText = "Couldn't delete the layout"
            failure.informativeText = error.localizedDescription
            failure.runModal()
        }
    }

    @objc private func saveLayout() {
        // Capture first: showing the save window activates this app and changes window order.
        let inventory = WindowInventory.capture()
        let screens = ScreenReader.currentScreens()
        saveLayoutWindow.present(inventory: inventory, screens: screens, library: library)
    }

    /// Steps through every desktop of every screen (the screens slide, then come back), then opens
    /// the Save window with what was found. Ignored while a sweep or a restore is running.
    @objc private func saveAllDesktops() {
        guard !DesktopSweeper.isRunning, !restorer.isRestoring else { return }
        Task { @MainActor [weak self] in
            let capture = await WindowInventory.captureAllDesktops()
            guard let self else { return }
            self.saveLayoutWindow.present(inventory: capture.inventory, screens: ScreenReader.currentScreens(), library: self.library,
                                          allDesktops: capture)
        }
    }

    private func showNotice(_ text: String) {
        log.notice("Notice: \(text, privacy: .public)")
        notice.show(text)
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
