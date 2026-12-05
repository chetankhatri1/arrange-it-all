import CoreGraphics

/// Where a drag-to-edge snap sends the window. Each region maps onto a built-in layout's box.
public enum EdgeRegion: Equatable, Sendable {
    case left, right, top, topLeft, topRight, bottomLeft, bottomRight

    public var layoutID: String {
        switch self {
        case .left, .right: BuiltInLayouts.halves.id
        case .top: BuiltInLayouts.fullScreen.id
        case .topLeft, .topRight, .bottomLeft, .bottomRight: BuiltInLayouts.quarters.id
        }
    }

    public var zoneIndex: Int {
        switch self {
        case .left, .top, .topLeft: 0
        case .right, .topRight: 1
        case .bottomLeft: 2
        case .bottomRight: 3
        }
    }
}

public struct EdgeMetrics: Equatable, Sendable {
    /// How close to an edge the pointer must be, in points.
    public var edgeThreshold: CGFloat = 6
    /// How far from the top or bottom still counts as a corner, in points.
    public var cornerSize: CGFloat = 40

    public static let standard = EdgeMetrics()

    public init() {}
}

/// The edge region under `point` on `screen`, measured against the whole screen frame.
///
/// A side only counts where it is open: where no other screen continues beyond it at this
/// point, so moving a window across to the next screen never snaps. The bottom edge on its
/// own never snaps, and the top edge doesn't maximise under the strip.
public func edgeRegion(
    at point: CGPoint,
    on screen: ScreenInfo,
    allScreens: [ScreenInfo],
    strip: StripGeometry?,
    metrics: EdgeMetrics = .standard
) -> EdgeRegion? {
    let frame = screen.frame
    func isOpen(_ probe: CGPoint) -> Bool { screenContaining(probe, in: allScreens) == nil }

    let nearTopCorner = point.y - frame.minY <= metrics.cornerSize
    let nearBottomCorner = frame.maxY - point.y <= metrics.cornerSize

    if point.x - frame.minX <= metrics.edgeThreshold, isOpen(CGPoint(x: frame.minX - 1, y: point.y)) {
        if nearTopCorner { return .topLeft }
        if nearBottomCorner { return .bottomLeft }
        return .left
    }
    if frame.maxX - point.x <= metrics.edgeThreshold, isOpen(CGPoint(x: frame.maxX + 1, y: point.y)) {
        if nearTopCorner { return .topRight }
        if nearBottomCorner { return .bottomRight }
        return .right
    }
    if point.y - frame.minY <= metrics.edgeThreshold, isOpen(CGPoint(x: point.x, y: frame.minY - 1)) {
        if let strip, strip.screenID == screen.id, (strip.frame.minX...strip.frame.maxX).contains(point.x) {
            return nil
        }
        return .top
    }
    return nil
}
