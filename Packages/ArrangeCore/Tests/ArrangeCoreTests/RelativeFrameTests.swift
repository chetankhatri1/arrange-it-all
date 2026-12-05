import CoreGraphics
import Testing
import ArrangeCore

private let laptop = ScreenInfo(id: "mbp", frame: CGRect(x: 0, y: 0, width: 1800, height: 1169), visibleFrame: CGRect(x: 0, y: 39, width: 1800, height: 1130))
private let big = ScreenInfo(id: "ext", frame: CGRect(x: -1020, y: -2160, width: 3840, height: 2160), visibleFrame: CGRect(x: -1020, y: -2135, width: 3840, height: 2135))

@Test func relativeFrameRoundTrips() {
    let absolute = CGRect(x: 900, y: 39, width: 900, height: 565)
    let relative = relativeFrame(of: absolute, in: laptop.visibleFrame)
    #expect(relative == CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5))
    #expect(absoluteFrame(fromRelative: relative, in: laptop.visibleFrame) == absolute)
}

@Test func missingScreenFallsBackToMainAtSameRelativePosition() {
    #expect(restoreFrame(relative: CGRect(x: 0.5, y: 0, width: 0.5, height: 1), savedScreenID: "ext", screens: [laptop]) == CGRect(x: 900, y: 39, width: 900, height: 1130))
}

@Test func connectedScreenIsUsedEvenWhenNotMain() {
    #expect(restoreFrame(relative: CGRect(x: 0, y: 0, width: 0.5, height: 1), savedScreenID: "ext", screens: [laptop, big]) == CGRect(x: -1020, y: -2135, width: 1920, height: 2135))
}

@Test func frameIsKeptInsideVisibleArea() {
    #expect(restoreFrame(relative: CGRect(x: 0.9, y: 0.9, width: 0.5, height: 0.5), savedScreenID: "mbp", screens: [laptop]) == CGRect(x: 900, y: 604, width: 900, height: 565))
    #expect(restoreFrame(relative: CGRect(x: -0.1, y: 0, width: 1.2, height: 1), savedScreenID: "mbp", screens: [laptop]) == CGRect(x: 0, y: 39, width: 1800, height: 1130))
    #expect(restoreFrame(relative: .zero, savedScreenID: "mbp", screens: []) == nil)
}
