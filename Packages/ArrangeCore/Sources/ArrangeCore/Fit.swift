import CoreGraphics

/// Where a window that didn't take the target size should sit.
///
/// On each axis: a window smaller than the box is centred in it; a window larger than the
/// box (it has a minimum size) is aligned to the box's top or left edge. The result is then
/// kept inside `bounds` (the screen's visible area) so the window never hangs off the screen
/// or under the Dock; a window larger than the screen keeps its top-left (and title bar) visible.
public func fittedFrame(actualSize: CGSize, in target: CGRect, within bounds: CGRect) -> CGRect {
    func origin(_ actual: CGFloat, _ min: CGFloat, _ length: CGFloat, _ boundsMin: CGFloat, _ boundsMax: CGFloat) -> CGFloat {
        let preferred = actual < length ? (min + (length - actual) / 2).rounded() : min
        return Swift.max(Swift.min(preferred, boundsMax - actual), boundsMin)
    }
    return CGRect(
        x: origin(actualSize.width, target.minX, target.width, bounds.minX, bounds.maxX),
        y: origin(actualSize.height, target.minY, target.height, bounds.minY, bounds.maxY),
        width: actualSize.width,
        height: actualSize.height
    )
}
