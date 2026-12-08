import AppKit
import ArrangeCore
import os

private let log = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "Drag")

/// Connects mouse events to the drag tracker, the overlay and the window mover.
@MainActor
final class DragCoordinator {
    /// False while paused: events are ignored, except that mouse-up still hides the overlay.
    var isEnabled = true {
        didSet { if !isEnabled { reset() } }
    }

    private let overlay: OverlayController
    private var tracker = DragTracker()
    private var window: AXWindow?
    private var screens: [ScreenInfo] = []
    private var strip: StripGeometry?

    /// Guards against a mouse-up we never see (⌘-Tab or Mission Control mid-drag): while the
    /// strip shows, a check every 0.25 s cancels the drag, without snapping, once the button
    /// has been up for two checks in a row. Two checks leave the real mouse-up time to arrive.
    private var watchdog: Timer?
    private var buttonUpChecks = 0

    init(overlay: OverlayController) {
        self.overlay = overlay
    }

    func handle(_ event: MonitoredEvent) {
        buttonUpChecks = 0
        guard isEnabled else {
            if case .up = event { reset() }
            return
        }

        let dragEvent: DragEvent
        switch event {
        case let .down(point):
            window = AXWindow.at(point)
            let frame = window?.frame
            log.debug("down at \(String(describing: point), privacy: .public): window \(frame.map { String(describing: $0) } ?? "none", privacy: .public)")
            dragEvent = .mouseDown(at: point, windowFrame: frame)
        case let .dragged(point):
            // Read the window's frame only until the gesture is decided.
            let isPressed = if case .pressed = tracker.phase { true } else { false }
            let frame = isPressed ? window?.frame : nil
            if isPressed {
                log.debug("dragged to \(String(describing: point), privacy: .public): window \(frame.map { String(describing: $0) } ?? "unreadable", privacy: .public)")
            }
            dragEvent = .mouseDragged(to: point, windowFrame: frame)
        case let .up(point):
            dragEvent = .mouseUp(at: point)
        case .escape:
            dragEvent = .escape
        }

        let before = tracker.phase
        let actions = tracker.handle(dragEvent)
        if tracker.phase != before {
            log.debug("phase \(String(describing: before), privacy: .public) → \(String(describing: self.tracker.phase), privacy: .public)")
        }
        for action in actions {
            perform(action)
        }
        if case .up = event {
            window = nil
        }
    }

    private func perform(_ action: DragAction) {
        switch action {
        case .showOverlay:
            screens = ScreenReader.currentScreens()
            strip = nil
            startWatchdog()
        case let .updatePointer(point):
            updatePointer(point)
        case .hideOverlay:
            overlay.hide()
            stopWatchdog()
        case let .commit(point):
            commit(at: point)
        }
    }

    private func updatePointer(_ point: CGPoint) {
        guard let screen = screenContaining(point, in: screens) else { return }
        if strip?.screenID != screen.id {
            let newStrip = makeStrip(layouts: BuiltInLayouts.all, on: screen)
            strip = newStrip
            overlay.show(strip: newStrip, on: screen)
        }
        let target = resolveTarget(at: point, screens: screens, strip: strip)
        overlay.update(hovered: target, preview: target.flatMap { targetFrame(for: $0, screens: screens) })
    }

    /// Snaps the window if it was dropped on a target. Dropped anywhere else, it was an
    /// ordinary move and is left alone.
    private func commit(at point: CGPoint) {
        guard let window,
              let target = resolveTarget(at: point, screens: screens, strip: strip),
              let frame = targetFrame(for: target, screens: screens),
              let bounds = screens.first(where: { $0.id == target.screenID })?.visibleFrame
        else {
            log.debug("drop at \(String(describing: point), privacy: .public): no target")
            return
        }
        log.debug("drop on \(target.layoutID, privacy: .public) box \(target.zoneIndex) → \(String(describing: frame), privacy: .public)")
        // After mouse-up, on the next run-loop turn, so the app has finished its own drag.
        DispatchQueue.main.async {
            WindowMover.move(window, to: frame, within: bounds)
        }
    }

    private func reset() {
        tracker = DragTracker()
        window = nil
        overlay.hide()
        stopWatchdog()
    }

    private func startWatchdog() {
        stopWatchdog()
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkButtonStillDown() }
        }
    }

    private func stopWatchdog() {
        watchdog?.invalidate()
        watchdog = nil
        buttonUpChecks = 0
    }

    private func checkButtonStillDown() {
        guard tracker.phase == .moving else {
            stopWatchdog()
            return
        }
        if NSEvent.pressedMouseButtons & 1 == 0 {
            buttonUpChecks += 1
            if buttonUpChecks >= 2 {
                for action in tracker.handle(.escape) {
                    perform(action)
                }
            }
        } else {
            buttonUpChecks = 0
        }
    }
}
