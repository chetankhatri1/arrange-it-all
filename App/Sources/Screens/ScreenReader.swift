import AppKit
import ArrangeCore

/// The connected displays, in global top-left coordinates.
enum ScreenReader {
    @MainActor
    static func currentScreens() -> [ScreenInfo] {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return [] }
        let primaryHeight = primary.frame.height
        return screens.map { screen in
            ScreenInfo(
                id: id(of: screen),
                frame: CoordinateSpace.flip(screen.frame, primaryScreenHeight: primaryHeight),
                visibleFrame: CoordinateSpace.flip(screen.visibleFrame, primaryScreenHeight: primaryHeight)
            )
        }
    }

    /// The display's UUID, which stays the same across reconnects and restarts.
    @MainActor
    private static func id(of screen: NSScreen) -> String {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else {
            return screen.localizedName
        }
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else {
            return "display-\(number.uint32Value)"
        }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
