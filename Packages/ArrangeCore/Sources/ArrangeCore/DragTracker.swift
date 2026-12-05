import CoreGraphics

/// A mouse or key event the drag gesture cares about, in global top-left coordinates.
public enum DragEvent: Equatable, Sendable {
    /// `windowFrame` is the frame of the standard window under the cursor, or nil if none.
    case mouseDown(at: CGPoint, windowFrame: CGRect?)
    /// `windowFrame` is that window's current frame. It may be nil once the gesture is
    /// confirmed (the app stops reading it), or if the read failed.
    case mouseDragged(to: CGPoint, windowFrame: CGRect?)
    case mouseUp(at: CGPoint)
    case escape
}

public enum DragPhase: Equatable, Sendable {
    /// No button held.
    case idle
    /// Button held on a window; not yet known to be a window move.
    case pressed(start: CGPoint, frame: CGRect)
    /// A confirmed window move: the strip is showing.
    case moving
    /// The user pressed Esc during a move; nothing more happens until mouse-up.
    case suppressed
    /// Not a window move (no window, or a resize); nothing happens until mouse-up.
    case ignored
}

public enum DragAction: Equatable, Sendable {
    case showOverlay
    case updatePointer(CGPoint)
    case hideOverlay
    case commit(at: CGPoint)
}

/// Decides when a mouse drag is a window move, and so when to show, update, hide and
/// commit the picker. Pure state machine: the app feeds it events and performs the actions.
public struct DragTracker: Sendable {
    public private(set) var phase: DragPhase = .idle
    private let threshold: CGFloat

    public init(threshold: CGFloat = 12) {
        self.threshold = threshold
    }

    public mutating func handle(_ event: DragEvent) -> [DragAction] {
        switch event {
        case let .mouseDown(point, frame):
            // A mouse-down outside .idle means we missed a mouse-up: recover first.
            let recovery: [DragAction] = phase == .idle ? [] : [.hideOverlay]
            phase = frame.map { .pressed(start: point, frame: $0) } ?? .ignored
            return recovery

        case let .mouseDragged(point, frame):
            switch phase {
            case let .pressed(start, startFrame):
                guard let frame else { return [] }   // failed read: no information
                if frame.size != startFrame.size {
                    phase = .ignored                 // a resize
                    return []
                }
                let distance = hypot(point.x - start.x, point.y - start.y)
                if distance >= threshold, frame.origin != startFrame.origin {
                    phase = .moving
                    return [.showOverlay, .updatePointer(point)]
                }
                return []
            case .moving:
                return [.updatePointer(point)]
            case .idle, .suppressed, .ignored:
                return []
            }

        case let .mouseUp(point):
            let wasMoving = phase == .moving
            phase = .idle
            return wasMoving ? [.hideOverlay, .commit(at: point)] : [.hideOverlay]

        case .escape:
            guard phase == .moving else { return [] }
            phase = .suppressed
            return [.hideOverlay]
        }
    }
}
