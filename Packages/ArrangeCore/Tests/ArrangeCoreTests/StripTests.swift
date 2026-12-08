import CoreGraphics
import Testing
import ArrangeCore

private let ext = ScreenInfo(id: "ext", frame: CGRect(x: 0, y: 0, width: 3840, height: 2160), visibleFrame: CGRect(x: 0, y: 25, width: 3840, height: 2135))

@Test func stripOn43IsCentredBelowMenuBar() {
    let s = makeStrip(layouts: BuiltInLayouts.all, on: ext)
    #expect(s.frame == CGRect(x: 1398, y: 49, width: 1044, height: 113))
    #expect(s.thumbnails[0].frame == CGRect(x: 1410, y: 61, width: 160, height: 89))
    #expect(s.thumbnails[2].layoutID == "six-grid")
    #expect(s.thumbnails[2].frame == CGRect(x: 1754, y: 61, width: 160, height: 89))
    #expect(s.thumbnails[2].cells[3] == CGRect(x: 1758, y: 106, width: 51, height: 40))
}

@Test func hitTestFindsCellAndScreen() {
    let s = makeStrip(layouts: BuiltInLayouts.all, on: ext)
    #expect(hitTest(CGPoint(x: 1770, y: 120), in: s) == SnapTarget(layoutID: "six-grid", zoneIndex: 3, screenID: "ext"))
    #expect(hitTest(CGPoint(x: 1755, y: 63), in: s) == SnapTarget(layoutID: "six-grid", zoneIndex: 0, screenID: "ext"))  // thumbnail margin clamps in
    #expect(hitTest(CGPoint(x: 1576, y: 100), in: s) == nil)   // between thumbnails
    #expect(hitTest(CGPoint(x: 1400, y: 55), in: s) == nil)    // strip padding
    #expect(hitTest(CGPoint(x: 100, y: 1000), in: s) == nil)   // elsewhere on screen
}

@Test func narrowScreenScalesThumbnails() {
    let small = ScreenInfo(id: "s", frame: CGRect(x: 0, y: 0, width: 1024, height: 768), visibleFrame: CGRect(x: 0, y: 25, width: 1024, height: 743))
    let s = makeStrip(layouts: BuiltInLayouts.all, on: small)
    #expect(s.thumbnails.allSatisfy { $0.frame.width == 139 })
    #expect(s.frame.width == 918)
    #expect(s.frame.minX == 53)
    #expect(s.frame.maxX <= small.visibleFrame.maxX)
}
