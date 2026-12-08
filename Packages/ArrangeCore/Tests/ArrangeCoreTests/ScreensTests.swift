import CoreGraphics
import Testing
import ArrangeCore

@Test func flipIsItsOwnInverse() {
    let r = CGRect(x: 100, y: 200, width: 300, height: 400)
    let f = CoordinateSpace.flip(r, primaryScreenHeight: 1000)
    #expect(f == CGRect(x: 100, y: 400, width: 300, height: 400))
    #expect(CoordinateSpace.flip(f, primaryScreenHeight: 1000) == r)
}

@Test func flipScreenAbovePrimary() {   // 43" above a 982-pt-tall laptop, shifted left
    let appKit = CGRect(x: -1164, y: 982, width: 3840, height: 2160)
    #expect(CoordinateSpace.flip(appKit, primaryScreenHeight: 982) == CGRect(x: -1164, y: -2160, width: 3840, height: 2160))
}

@Test func screenContainingHandlesNegativeCoordinates() {
    let laptop = ScreenInfo(id: "mbp", frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: CGRect(x: 0, y: 33, width: 1512, height: 949))
    let ext = ScreenInfo(id: "ext", frame: CGRect(x: -1164, y: -2160, width: 3840, height: 2160), visibleFrame: CGRect(x: -1164, y: -2135, width: 3840, height: 2135))
    #expect(screenContaining(CGPoint(x: -500, y: -10), in: [laptop, ext])?.id == "ext")
    #expect(screenContaining(CGPoint(x: 10, y: 10), in: [laptop, ext])?.id == "mbp")
    #expect(screenContaining(CGPoint(x: 3000, y: 500), in: [laptop, ext]) == nil)
}
