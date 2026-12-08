import CoreGraphics

/// `frame` as fractions of `area` (0…1 when it lies inside). No rounding.
public func relativeFrame(of frame: CGRect, in area: CGRect) -> CGRect {
    CGRect(
        x: (frame.minX - area.minX) / area.width,
        y: (frame.minY - area.minY) / area.height,
        width: frame.width / area.width,
        height: frame.height / area.height
    )
}

/// The frame in points for fractions of `area`. Each edge is computed exactly and rounded
/// on its own, as `zoneFrame` does, so neighbouring frames share edges.
public func absoluteFrame(fromRelative relative: CGRect, in area: CGRect) -> CGRect {
    func edge(_ fraction: CGFloat, _ start: CGFloat, _ length: CGFloat) -> CGFloat {
        (start + fraction * length).rounded(.toNearestOrAwayFromZero)
    }
    let minX = edge(relative.minX, area.minX, area.width)
    let maxX = edge(relative.maxX, area.minX, area.width)
    let minY = edge(relative.minY, area.minY, area.height)
    let maxY = edge(relative.maxY, area.minY, area.height)
    return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
}

/// Where a saved window goes now: on its saved screen if that is connected, otherwise on the
/// main screen (`screens.first`) at the same relative position. The result is kept inside the
/// screen's visible area: shrunk on any side longer than it, then shifted in. Nil when no
/// screen is connected.
public func restoreFrame(relative: CGRect, savedScreenID: String, screens: [ScreenInfo]) -> CGRect? {
    guard let screen = screens.first(where: { $0.id == savedScreenID }) ?? screens.first else {
        return nil
    }
    let area = screen.visibleFrame
    let frame = absoluteFrame(fromRelative: relative, in: area)
    let width = min(frame.width, area.width)
    let height = min(frame.height, area.height)
    return CGRect(
        x: max(min(frame.minX, area.maxX - width), area.minX),
        y: max(min(frame.minY, area.maxY - height), area.minY),
        width: width,
        height: height
    )
}
