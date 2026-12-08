import AppKit
import ArrangeCore
import os

private let log = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "Sweep")

/// Steps through every desktop of every screen with ⌃← / ⌃→, as the keyboard would, runs `visit`
/// on each, and returns each screen to the desktop it started on (design: "The sweep").
/// `DesktopSweep` decides what to press; this presses it and watches what happens.
@MainActor
enum DesktopSweeper {
    struct ScreenResult: Equatable, Sendable {
        let screenID: String
        /// Desktops found: the highest position seen if the sweep stopped on this screen.
        let count: Int
        /// The position the screen started on; 0 if the sweep stopped before finding it.
        let home: Int
        let visited: [Int]
    }

    struct Result: Equatable, Sendable {
        var screens: [ScreenResult] = []
        var stopped: SweepStop?
    }

    /// Sweeps the screens one at a time, the one under the pointer last, so the user ends where
    /// they started. `visit` gets the screen and the desktop's position; it returns false to stop
    /// (recorded as the user taking over).
    static func sweep(screens: [ScreenInfo], visit: @MainActor (ScreenInfo, Int) async -> Bool) async -> Result {
        isRunning = true
        defer { isRunning = false }
        let runner = Runner()
        running = runner
        defer {
            runner.close()
            running = nil
        }
        let origin = runner.pointerHome
        let current = screenContaining(origin, in: screens)
        let ordered = screens.filter { $0.id != current?.id } + (current.map { [$0] } ?? [])
        var result = Result()
        for screen in ordered {
            let (screenResult, stop) = await runner.sweepScreen(screen, visit: visit)
            if let screenResult { result.screens.append(screenResult) }
            if let stop {
                result.stopped = stop
                break
            }
        }
        if result.stopped != .userTookOver, !runner.userTookOver() {
            runner.movePointer(to: origin)
        }
        log.notice("Sweep: \(result.screens.count) screens, \(result.screens.map(\.visited.count).reduce(0, +)) desktops visited, stopped=\(String(describing: result.stopped), privacy: .public)")
        return result
    }

    /// True while a sweep runs: a second one must not start.
    private(set) static var isRunning = false
    private static weak var running: Runner?

    /// For a visit: true if the desktop changed since the visit began (opening or activating an
    /// app can jump to another desktop). The visit should then stop without moving anything.
    static var desktopChangedDuringVisit: Bool { running?.desktopChanged ?? false }

    /// For a visit: true if the user has moved the pointer, pressed a button or typed since the
    /// sweep last checked. The visit should then stop without moving anything more.
    static var userTookOverDuringVisit: Bool { running?.userTookOver() ?? false }

    /// For a visit: where the sweep left the pointer. Strip clicks during a visit must find it
    /// there, not wherever it is when they start.
    static var expectedPointer: CGPoint? { running?.expectedPointer }

    /// The window-server numbers of the windows showing on `screen`, to tell when a switch has settled.
    static func visibleWindowNumbers(on screen: ScreenInfo) -> Set<Int> {
        Set(WindowInventory.onScreenWindows().filter { screen.frame.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY)) }.map(\.number))
    }

    /// `jumped`: a desktop change came before the key, so the count of steps from home no
    /// longer says where the screen is.
    @MainActor
    private final class Runner {
        let pointerHome = StageManager.pointerLocation()
        private let watch = SyntheticInput.Watch()
        private(set) var expectedPointer: CGPoint
        private let changes = OSAllocatedUnfairLock(initialState: 0)
        private var expectedChanges = 0
        private var observer: NSObjectProtocol?

        init() {
            expectedPointer = pointerHome
            let changes = changes
            observer = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
                changes.withLock { $0 += 1 }
            }
        }

        func close() {
            watch.stop()
            if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
            observer = nil
        }

        private var changeCount: Int { changes.withLock { $0 } }
        var desktopChanged: Bool { changeCount != expectedChanges }

        /// The pointer isn't where the sweep left it, a button is down, or the user typed or clicked.
        func userTookOver() -> Bool {
            let at = StageManager.pointerLocation()
            let moved = hypot(at.x - expectedPointer.x, at.y - expectedPointer.y) > 2
            let buttons = NSEvent.pressedMouseButtons != 0
            let foreign = watch.userActed
            if moved || buttons || foreign {
                log.notice("Sweep: user took over: pointer \(Int(at.x)),\(Int(at.y)) expected \(Int(self.expectedPointer.x)),\(Int(self.expectedPointer.y)); buttons=\(buttons); key or click=\(foreign)")
            }
            return moved || buttons || foreign
        }

        func movePointer(to point: CGPoint) {
            guard let event = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left) else { return }
            SyntheticInput.post(event)
            expectedPointer = point
        }

        func sweepScreen(_ screen: ScreenInfo, visit: @MainActor (ScreenInfo, Int) async -> Bool) async -> (ScreenResult?, SweepStop?) {
            if userTookOver() { return (nil, .userTookOver) }
            movePointer(to: CGPoint(x: screen.frame.midX, y: screen.frame.midY))
            try? await Task.sleep(for: .milliseconds(150))

            var machine = DesktopSweep()
            var step = machine.next(.start)
            var offset = SweepOffset()
            var home = 0
            var visited: [Int] = []
            /// Going back by the steps counted is worth one try while they still say where the
            /// screen is: not after a desktop change the sweep didn't cause.
            func stopped(_ reason: SweepStop) async -> (ScreenResult?, SweepStop?) {
                var reason = reason
                if reason != .userTookOver, offset.known, offset.steps != 0, await !returnHome(screen, offset: &offset) {
                    reason = .userTookOver
                }
                log.notice("Sweep: screen \(screen.id.prefix(8), privacy: .public) stopped (\(String(describing: reason), privacy: .public)) after visiting \(visited, privacy: .public), \(offset.steps) from home")
                return (ScreenResult(screenID: screen.id, count: visited.max() ?? 0, home: home, visited: visited), reason)
            }
            while true {
                switch step {
                case .press(let key):
                    let result = await press(key, on: screen)
                    offset.record(result, key: key)
                    switch result {
                    case .moved: step = machine.next(.moved)
                    case .edge: step = machine.next(.edge)
                    case .jumped: return await stopped(.unexpectedDesktopChange)
                    case .stopped(let reason): return await stopped(reason)
                    }
                case .visit(let position):
                    if visited.isEmpty { home = 1 - offset.steps }
                    visited.append(position)
                    let carryOn = await visit(screen, position)
                    if desktopChanged {
                        offset.lose()
                        return await stopped(.unexpectedDesktopChange)
                    }
                    guard carryOn else { return await stopped(.userTookOver) }
                    step = machine.next(.visited)
                case .finished(let count, let home):
                    log.notice("Sweep: screen \(screen.id.prefix(8), privacy: .public) has \(count) desktops, started on \(home)")
                    return (ScreenResult(screenID: screen.id, count: count, home: home, visited: visited), nil)
                case .stopped(let reason):
                    return await stopped(reason)
                }
            }
        }

        /// One try at getting back to the starting desktop after a stop. False if the user took over.
        private func returnHome(_ screen: ScreenInfo, offset: inout SweepOffset) async -> Bool {
            expectedChanges = changeCount
            let key: SweepKey = offset.steps > 0 ? .left : .right
            while offset.steps != 0 {
                let result = await press(key, on: screen)
                offset.record(result, key: key)
                switch result {
                case .moved: continue
                case .stopped(.userTookOver): return false
                case .edge, .jumped, .stopped: return true
                }
            }
            return true
        }

        /// Presses ⌃← or ⌃→ with the pointer on `screen`, then waits: a Space change within 1.5 s
        /// that settles (the screen's windows unchanged for 300 ms) within 2 s of the key is a move;
        /// no change within 1.5 s is an edge.
        private func press(_ key: SweepKey, on screen: ScreenInfo) async -> PressResult {
            if userTookOver() { return .stopped(.userTookOver) }
            let before = changeCount
            guard before == expectedChanges else { return .jumped }
            log.notice("Sweep: key \(key == .left ? "⌃←" : "⌃→", privacy: .public) on \(screen.id.prefix(8), privacy: .public)")
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: nil, virtualKey: key == .left ? 123 : 124, keyDown: down) else {
                    return .stopped(.lostTrack)
                }
                event.flags = [.maskControl, .maskSecondaryFn, .maskNumericPad]
                SyntheticInput.post(event)
            }
            let clock = ContinuousClock()
            let pressed = clock.now
            while changeCount == before, clock.now < pressed + .milliseconds(1500) {
                try? await Task.sleep(for: .milliseconds(25))
            }
            guard changeCount != before else { return .edge }

            var last = DesktopSweeper.visibleWindowNumbers(on: screen)
            var stableSince = clock.now
            while clock.now < pressed + .seconds(2) {
                try? await Task.sleep(for: .milliseconds(50))
                if changeCount > before + 1 { return .stopped(.unexpectedDesktopChange) }
                let now = DesktopSweeper.visibleWindowNumbers(on: screen)
                if now != last {
                    last = now
                    stableSince = clock.now
                } else if clock.now - stableSince >= .milliseconds(300) {
                    expectedChanges = before + 1
                    return .moved
                }
            }
            return .stopped(.didNotLand)
        }
    }
}
