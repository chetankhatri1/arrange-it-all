import CoreGraphics

/// A display, in global top-left-origin coordinates (the Accessibility/CoreGraphics space):
/// the origin is the top-left of the primary screen and y grows downwards.
public struct ScreenInfo: Equatable, Sendable {
    /// Opaque, stable identifier (the app uses the display UUID).
    public let id: String
    /// The whole screen.
    public let frame: CGRect
    /// The screen minus the menu bar and Dock: the area that zones divide.
    public let visibleFrame: CGRect

    public init(id: String, frame: CGRect, visibleFrame: CGRect) {
        self.id = id
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

/// Converts between AppKit's bottom-left-origin space and the top-left-origin space.
/// The conversion is its own inverse.
public enum CoordinateSpace {
    public static func flip(_ rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public static func flip(_ point: CGPoint, primaryScreenHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryScreenHeight - point.y)
    }
}

/// The screen whose frame contains `point`, if any.
public func screenContaining(_ point: CGPoint, in screens: [ScreenInfo]) -> ScreenInfo? {
    screens.first { $0.frame.contains(point) }
}
