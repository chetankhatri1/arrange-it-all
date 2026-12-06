import CoreGraphics
import Foundation

/// A screen as it was when a layout was saved (a copy of its `ScreenInfo`).
public struct SavedScreen: Codable, Equatable, Sendable {
    public let id: String
    public let frame: CGRect
    public let visibleFrame: CGRect

    public init(id: String, frame: CGRect, visibleFrame: CGRect) {
        self.id = id
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

/// One window in a saved layout.
public struct SavedWindow: Codable, Equatable, Sendable {
    public let bundleID: String
    /// The app's name at save time, for display.
    public let appName: String
    public let title: String
    /// The window's position in its app's window list at save time.
    public let indexInApp: Int
    public let screenID: String
    /// The frame in fractions of the screen's visible area.
    public let relativeFrame: CGRect
    /// The frame in global top-left points, kept for reference and bug reports.
    public let absoluteFrame: CGRect
    public let isMinimized: Bool
    /// The window server's number at save time, when it could be told apart from the app's
    /// other windows. Identifies the window exactly for as long as the app keeps running.
    public let windowNumber: Int?

    public init(bundleID: String, appName: String, title: String, indexInApp: Int, screenID: String,
                relativeFrame: CGRect, absoluteFrame: CGRect, isMinimized: Bool, windowNumber: Int? = nil) {
        self.bundleID = bundleID
        self.appName = appName
        self.title = title
        self.indexInApp = indexInApp
        self.screenID = screenID
        self.relativeFrame = relativeFrame
        self.absoluteFrame = absoluteFrame
        self.isMinimized = isMinimized
        self.windowNumber = windowNumber
    }
}

/// A named arrangement of windows and their apps.
public struct SavedLayout: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public let createdAt: Date
    /// The screens the layout was made on.
    public let screens: [SavedScreen]
    public let windows: [SavedWindow]

    public init(id: UUID, name: String, createdAt: Date, screens: [SavedScreen], windows: [SavedWindow]) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.screens = screens
        self.windows = windows
    }
}
