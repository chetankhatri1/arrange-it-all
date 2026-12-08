import ApplicationServices
import ArrangeCore
import os

private let log = Logger(subsystem: "io.github.chetankhatri1.ArrangeItAll", category: "WindowMover")

/// Moves and resizes another app's window. Never throws: failures are logged and the
/// window is left wherever it ended up.
enum WindowMover {
    private static let enhancedUserInterface = "AXEnhancedUserInterface"

    /// `bounds` is the visible area of the target's screen; a window that can't take the
    /// target size is kept inside it.
    @MainActor
    static func move(_ window: AXWindow, to target: CGRect, within bounds: CGRect) {
        let app = AXUIElementCreateApplication(window.pid)

        // Chromium and Electron apps (Chrome, VS Code, Slack…) turn on AXEnhancedUserInterface
        // when an assistive app is present, and then animate or ignore size/position changes.
        // Turning it off for the move and back on afterwards is the technique Rectangle uses
        // (https://github.com/rxhanson/Rectangle, MIT).
        let enhanced = app.bool(enhancedUserInterface) == true
        if enhanced { set(app, enhancedUserInterface, kCFBooleanFalse) }
        defer { if enhanced { set(app, enhancedUserInterface, kCFBooleanTrue) } }

        // Size first so the window fits on the destination screen, position, then size again
        // because some apps clamp the size to the screen the window was on.
        setSize(window, target.size)
        setPosition(window, target.origin)
        setSize(window, target.size)

        // A window with a minimum or fixed size: keep its size and place it inside the box.
        if let actual = window.frame, actual.size != target.size {
            setPosition(window, fittedFrame(actualSize: actual.size, in: target, within: bounds).origin)
        }
    }

    private static func setSize(_ window: AXWindow, _ size: CGSize) {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return }
        set(window.element, kAXSizeAttribute, value)
    }

    private static func setPosition(_ window: AXWindow, _ origin: CGPoint) {
        var origin = origin
        guard let value = AXValueCreate(.cgPoint, &origin) else { return }
        set(window.element, kAXPositionAttribute, value)
    }

    private static func set(_ element: AXUIElement, _ attribute: String, _ value: CFTypeRef) {
        let error = AXUIElementSetAttributeValue(element, attribute as CFString, value)
        if error != .success {
            log.error("Setting \(attribute, privacy: .public) failed: AXError \(error.rawValue)")
        }
    }
}
