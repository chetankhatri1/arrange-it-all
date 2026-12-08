/// A desktop key the sweep presses: ⌃← or ⌃→.
public enum SweepKey: Equatable, Sendable { case left, right }

/// What happened since the sweep's last step.
public enum SweepEvent: Equatable, Sendable {
    /// Begin, on the screen's current desktop.
    case start
    /// The key switched desktop, and the new one has settled.
    case moved
    /// The key changed nothing: the first or last desktop.
    case edge
    /// The work on the desktop asked for is done.
    case visited
}

/// Why a sweep stopped before finishing.
public enum SweepStop: Equatable, Sendable {
    case userTookOver
    case unexpectedDesktopChange
    case didNotLand
    case tooManyDesktops
    case lostTrack
}

/// What to do next.
public enum SweepStep: Equatable, Sendable {
    case press(SweepKey)
    /// Do the work for this desktop (its position from the left, from 1), then send `.visited`.
    case visit(position: Int)
    /// Done, and back on the desktop it started on.
    case finished(count: Int, home: Int)
    case stopped(SweepStop)
}

/// Visits every desktop of one screen and returns to the one it started on:
/// left to the first desktop, counting the steps (that gives home's position); then right,
/// visiting each, to the last; then left back home. Pure: the app presses the keys and
/// reports what happened.
public struct DesktopSweep: Sendable {
    /// A safety cap on desktops per screen.
    public static let maxDesktops = 16

    private enum Phase: Sendable { case idle, findingFirst, awaitingVisit, walkingRight, returning, ended(SweepStep) }

    private var phase = Phase.idle
    private var leftMoves = 0
    private var home = 1
    private var position = 1
    private var stepsBack = 0

    public init() {}

    public mutating func next(_ event: SweepEvent) -> SweepStep {
        switch (phase, event) {
        case let (.ended(step), _):
            return step
        case (.idle, .start):
            phase = .findingFirst
            return .press(.left)
        case (.findingFirst, .moved):
            leftMoves += 1
            return leftMoves + 1 > Self.maxDesktops ? end(.stopped(.tooManyDesktops)) : .press(.left)
        case (.findingFirst, .edge):
            home = leftMoves + 1
            position = 1
            phase = .awaitingVisit
            return .visit(position: 1)
        case (.awaitingVisit, .visited):
            phase = .walkingRight
            return .press(.right)
        case (.walkingRight, .moved):
            position += 1
            if position > Self.maxDesktops { return end(.stopped(.tooManyDesktops)) }
            phase = .awaitingVisit
            return .visit(position: position)
        case (.walkingRight, .edge):
            stepsBack = position - home
            if stepsBack == 0 { return end(.finished(count: position, home: home)) }
            phase = .returning
            return .press(.left)
        case (.returning, .moved):
            stepsBack -= 1
            return stepsBack == 0 ? end(.finished(count: position, home: home)) : .press(.left)
        default:
            return end(.stopped(.lostTrack))
        }
    }

    private mutating func end(_ step: SweepStep) -> SweepStep {
        phase = .ended(step)
        return step
    }
}

/// How one press of ⌃← or ⌃→ turned out.
public enum PressResult: Equatable, Sendable {
    case moved, edge
    /// The desktop changed before the key was pressed: something else switched it.
    case jumped
    case stopped(SweepStop)
}

/// How far a screen is from the desktop it started on, kept press by press so a stopped sweep
/// can go back.
public struct SweepOffset: Equatable, Sendable {
    /// Desktops to the right of the start (negative: to the left).
    public private(set) var steps = 0
    /// False once the desktop changed in a way the sweep didn't cause: `steps` no longer says where it is.
    public private(set) var known = true

    public init() {}

    public mutating func record(_ result: PressResult, key: SweepKey) {
        switch result {
        // A switch that didn't settle still happened: macOS announced it.
        case .moved, .stopped(.didNotLand): steps += key == .left ? -1 : 1
        case .jumped: known = false
        case .edge, .stopped: break
        }
    }

    /// The desktop changed during a visit, not by a key.
    public mutating func lose() { known = false }
}
