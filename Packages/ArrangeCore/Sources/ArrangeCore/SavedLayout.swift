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
    /// The window's desktop at save time: its position on its screen, counted from the left
    /// from 1. Nil for layouts saved from one desktop, and in a layout saved from all desktops
    /// for a window shown on every desktop.
    public let desktop: Int?

    public init(bundleID: String, appName: String, title: String, indexInApp: Int, screenID: String,
                relativeFrame: CGRect, absoluteFrame: CGRect, isMinimized: Bool, windowNumber: Int? = nil, desktop: Int? = nil) {
        self.bundleID = bundleID
        self.appName = appName
        self.title = title
        self.indexInApp = indexInApp
        self.screenID = screenID
        self.relativeFrame = relativeFrame
        self.absoluteFrame = absoluteFrame
        self.isMinimized = isMinimized
        self.windowNumber = windowNumber
        self.desktop = desktop
    }

    /// The saved desktop this window was on, for layouts saved from all desktops.
    public var desktopKey: DesktopKey? {
        desktop.map { DesktopKey(screenID: screenID, number: $0) }
    }
}

/// One desktop of one screen as saved: the screen's ID and the desktop's position from the left.
public struct DesktopKey: Hashable, Sendable, Comparable {
    public let screenID: String
    public let number: Int

    public init(screenID: String, number: Int) {
        self.screenID = screenID
        self.number = number
    }

    public static func < (lhs: DesktopKey, rhs: DesktopKey) -> Bool {
        (lhs.screenID, lhs.number) < (rhs.screenID, rhs.number)
    }
}

/// What a save from all desktops found on one screen.
public struct SavedScreenDesktops: Codable, Equatable, Sendable {
    public let screenID: String
    /// How many desktops the screen had (the highest position seen, if the save was stopped).
    public let count: Int
    /// The positions the save visited, empty desktops included.
    public let reached: [Int]

    public init(screenID: String, count: Int, reached: [Int]) {
        self.screenID = screenID
        self.count = count
        self.reached = reached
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
    /// Per screen, the desktops a save from all desktops found. Nil for one-desktop layouts.
    public let desktops: [SavedScreenDesktops]?

    public init(id: UUID, name: String, createdAt: Date, screens: [SavedScreen], windows: [SavedWindow],
                desktops: [SavedScreenDesktops]? = nil) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.screens = screens
        self.windows = windows
        self.desktops = desktops
    }
}

/// The layout with the window numbers dropped for apps that started after it was saved: their
/// windows have new numbers, and an old one could now name another window. Apps with no known
/// launch date keep theirs.
public func withStaleWindowNumbersDropped(_ layout: SavedLayout, launchDates: [String: Date]) -> SavedLayout {
    let windows = layout.windows.map { window -> SavedWindow in
        guard let launched = launchDates[window.bundleID], launched > layout.createdAt, window.windowNumber != nil else { return window }
        return SavedWindow(bundleID: window.bundleID, appName: window.appName, title: window.title, indexInApp: window.indexInApp,
                           screenID: window.screenID, relativeFrame: window.relativeFrame, absoluteFrame: window.absoluteFrame,
                           isMinimized: window.isMinimized, windowNumber: nil, desktop: window.desktop)
    }
    return SavedLayout(id: layout.id, name: layout.name, createdAt: layout.createdAt, screens: layout.screens, windows: windows,
                       desktops: layout.desktops)
}
