import CoreGraphics
import Testing
import ArrangeCore

private let frame = CGRect(x: 0, y: 39, width: 900, height: 1130)

@Test func windowNumberLinksTheOneWindowWithTheSameBounds() {
    let onScreen = [OnScreenWindow(pid: 7, layer: 0, bounds: CGRect(x: 1, y: 40, width: 899, height: 1129), alpha: 1, number: 41),
                    OnScreenWindow(pid: 7, layer: 0, bounds: CGRect(x: 900, y: 39, width: 900, height: 1130), alpha: 1, number: 42),
                    OnScreenWindow(pid: 8, layer: 0, bounds: frame, alpha: 1, number: 43)]
    #expect(windowNumber(for: frame, pid: 7, onScreen: onScreen) == 41)
}

@Test func windowNumberIsNilWhenAmbiguousOrMissing() {
    let twins = [OnScreenWindow(pid: 7, layer: 0, bounds: frame, alpha: 1, number: 41),
                 OnScreenWindow(pid: 7, layer: 0, bounds: frame, alpha: 1, number: 42)]
    #expect(windowNumber(for: frame, pid: 7, onScreen: twins) == nil)
    #expect(windowNumber(for: frame, pid: 7, onScreen: [OnScreenWindow(pid: 7, layer: 3, bounds: frame, alpha: 1, number: 44)]) == nil)
}

@Test func onTheDesktopNeedsMatchingBoundsUnlessMinimised() {
    let shown = [OnScreenWindow(pid: 7, layer: 0, bounds: CGRect(x: 2, y: 41, width: 898, height: 1128), alpha: 1, number: 1)]
    #expect(isOnCurrentDesktop(frame, minimized: false, pid: 7, onScreen: shown))
    #expect(!isOnCurrentDesktop(frame.offsetBy(dx: 3, dy: 0), minimized: false, pid: 7, onScreen: shown))
    #expect(!isOnCurrentDesktop(frame, minimized: false, pid: 8, onScreen: shown))
    #expect(isOnCurrentDesktop(frame, minimized: true, pid: 8, onScreen: []))
}

@Test func stageManagerThumbnailDoesNotCountAsTheWindow() {
    let parked = [OnScreenWindow(pid: 7, layer: 0, bounds: CGRect(x: 15, y: 436, width: 125, height: 137), alpha: 1, number: 9)]
    #expect(!isOnCurrentDesktop(frame, minimized: false, pid: 7, onScreen: parked))
}

@Test func parkedTwinAtTheSameSpotIsNotShowingAndNeitherIsNumbered() {   // one on stage, one in the strip, same frame
    let onScreen = [OnScreenWindow(pid: 7, layer: 0, bounds: frame, alpha: 1, number: 41),
                    OnScreenWindow(pid: 7, layer: 0, bounds: CGRect(x: 57, y: 553, width: 72, height: 136), alpha: 1, number: 42)]
    let links = linkWindows([(frame, false), (frame, false)], pid: 7, onScreen: onScreen)
    #expect(links == [WindowLink(isShowing: true, number: nil), WindowLink(isShowing: false, number: nil)])
}

@Test func overlappingWindowsThatAreBothShownAreBothShowing() {
    let onScreen = [OnScreenWindow(pid: 7, layer: 0, bounds: frame, alpha: 1, number: 41),
                    OnScreenWindow(pid: 7, layer: 0, bounds: frame, alpha: 1, number: 42)]
    #expect(linkWindows([(frame, false), (frame, false)], pid: 7, onScreen: onScreen)
            == [WindowLink(isShowing: true, number: nil), WindowLink(isShowing: true, number: nil)])
}

@Test func separateWindowsLinkOneToOneAndMinimisedCountsAsHere() {
    let right = CGRect(x: 900, y: 39, width: 900, height: 1130)
    let onScreen = [OnScreenWindow(pid: 7, layer: 0, bounds: right, alpha: 1, number: 42),
                    OnScreenWindow(pid: 7, layer: 0, bounds: frame, alpha: 1, number: 41)]
    #expect(linkWindows([(frame, false), (right, false), (frame, true)], pid: 7, onScreen: onScreen)
            == [WindowLink(isShowing: true, number: 41), WindowLink(isShowing: true, number: 42), WindowLink(isShowing: true, number: nil)])
}
