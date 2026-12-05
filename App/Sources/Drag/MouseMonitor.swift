import AppKit
import ArrangeCore

enum MonitoredEvent: Equatable {
    case down(CGPoint)
    case dragged(CGPoint)
    case up(CGPoint)
    case escape
}

/// Watches left-mouse and Esc events in other apps. Points are global top-left coordinates.
/// Global monitors only observe: they never block or change the events.
@MainActor
final class MouseMonitor {
    private static let escapeKeyCode: UInt16 = 53

    private let onEvent: @MainActor (MonitoredEvent) -> Void
    private var monitors: [Any] = []

    init(onEvent: @escaping @MainActor (MonitoredEvent) -> Void) {
        self.onEvent = onEvent
    }

    func start() {
        guard monitors.isEmpty else { return }
        let mouse = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.forwardMouse(type) }
        }
        let keys = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == Self.escapeKeyCode else { return }
            MainActor.assumeIsolated { self?.onEvent(.escape) }
        }
        monitors = [mouse, keys].compactMap { $0 }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    private func forwardMouse(_ type: NSEvent.EventType) {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let point = CoordinateSpace.flip(NSEvent.mouseLocation, primaryScreenHeight: primaryHeight)
        switch type {
        case .leftMouseDown: onEvent(.down(point))
        case .leftMouseDragged: onEvent(.dragged(point))
        case .leftMouseUp: onEvent(.up(point))
        default: break
        }
    }
}
