#if DEBUG
import AppKit
import ArrangeCore
import os

private let log = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "StageProbe")

/// Debug experiment: performs one Stage Manager strip action and logs, over 3 seconds, which
/// apps' windows are on the stage and what the strip holds. Logs app names only, no titles.
@MainActor
enum StageProbe {
    /// `spec` is "press:<n>" or "add:<n>" (strip entry index), or "look" to only log.
    static func run(_ spec: String) async {
        state("before")
        let parts = spec.split(separator: ":")
        let entries = StageManager.stripEntries()
        if parts.count == 2, let index = Int(parts[1]), entries.indices.contains(index) {
            if parts[0] == "press" { StageManager.bringToStage(entries[index]) } else { StageManager.addToStage(entries[index]) }
            log.notice("Probe: performed \(String(parts[0]), privacy: .public) on entry \(index)")
        }
        for delay in [250, 500, 1000, 1500, 2000, 3000] {
            try? await Task.sleep(for: .milliseconds(delay == 250 ? 250 : (delay == 500 ? 250 : 500)))
            state("+\(delay)ms")
        }
    }

    private static func state(_ label: String) {
        let onScreen = WindowInventory.onScreenWindows()
        var showing: [String] = []
        var parked: [String] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            let readable = AXWindow.windows(ofPID: app.processIdentifier).compactMap { window -> (frame: CGRect, minimized: Bool)? in
                window.frame.map { ($0, window.isMinimized) }
            }
            guard !readable.isEmpty else { continue }
            let links = linkWindows(readable, pid: app.processIdentifier, onScreen: onScreen)
            let name = app.localizedName ?? "?"
            let shown = links.filter(\.isShowing).count
            if shown > 0 { showing.append("\(name)×\(shown)") }
            if shown < links.count { parked.append("\(name)×\(links.count - shown)") }
        }
        let entries = StageManager.stripEntries()
        let entryApps = entries.map { entry -> String in
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
                let titles = AXWindow.windows(ofPID: app.processIdentifier).map(\.title)
                if !stripEntriesToStage(entryTitles: [entry.title], appWindowTitles: [titles]).isEmpty {
                    return app.localizedName ?? "?"
                }
            }
            return "(no match)"
        }
        let stripFrame = entries.first.flatMap { $0.element.point(kAXPositionAttribute) }.map { "\(Int($0.x)),\(Int($0.y))" } ?? "-"
        log.notice("Probe \(label, privacy: .public): stage=[\(showing.joined(separator: ", "), privacy: .public)] notShowing=[\(parked.joined(separator: ", "), privacy: .public)] strip(\(entries.count), first at \(stripFrame, privacy: .public))=[\(entryApps.joined(separator: ", "), privacy: .public)]")
    }
}
#endif
