import AppKit
import os

private let log = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "Sweep")

/// Posts the app's own keyboard and mouse events, marked so they can be told from the user's.
/// A sweep stops at the first sign of the user, and must not take its own events for one.
///
/// Why a mark rather than `CGEventSource.secondsSinceLastEventType`: measured 8 Dec 2026, the
/// window server records the app's own posted keys 0.37–0.46 s earlier than they were sent, and
/// only 100–400 ms afterwards, so comparing against the app's own send times can't be made reliable.
@MainActor
enum SyntheticInput {
    /// Set in `eventSourceUserData` on every event the app posts ("ArIA").
    nonisolated static let mark: Int64 = 0x4172_4941

    static func post(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: mark)
        event.post(tap: .cghidEventTap)
    }

    /// Watches, while it exists, for a key press or mouse button press the app didn't post.
    @MainActor
    final class Watch {
        private(set) var userActed = false
        private var monitors: [Any] = []

        init(matching mask: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) {
            if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
                MainActor.assumeIsolated { self?.saw(event) }
            }) { monitors.append(global) }
            if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
                MainActor.assumeIsolated { self?.saw(event) }
                return event
            }) { monitors.append(local) }
        }

        func stop() {
            monitors.forEach(NSEvent.removeMonitor)
            monitors = []
        }

        private func saw(_ event: NSEvent) {
            let ours = event.cgEvent?.getIntegerValueField(.eventSourceUserData) == SyntheticInput.mark
            #if DEBUG
            log.notice("Watch saw \(ours ? "own" : "user", privacy: .public) event type \(event.type.rawValue)")
            #endif
            if !ours { userActed = true }
        }
    }
}
