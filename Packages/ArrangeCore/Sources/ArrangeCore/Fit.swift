import CoreGraphics

/// Where a window that didn't take the target size should sit inside the target box.
///
/// On each axis: a window smaller than the box is centred in it; a window larger than the
/// box (it has a minimum size) is aligned to the box's top or left edge.
public func fittedFrame(actualSize: CGSize, in target: CGRect) -> CGRect {
    func origin(_ actual: CGFloat, _ min: CGFloat, _ length: CGFloat) -> CGFloat {
        actual < length ? (min + (length - actual) / 2).rounded() : min
    }
    return CGRect(
        x: origin(actualSize.width, target.minX, target.width),
        y: origin(actualSize.height, target.minY, target.height),
        width: actualSize.width,
        height: actualSize.height
    )
}
