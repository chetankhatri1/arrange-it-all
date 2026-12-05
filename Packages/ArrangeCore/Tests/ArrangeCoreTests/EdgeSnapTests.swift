import CoreGraphics
import Testing
import ArrangeCore

private let mbp = ScreenInfo(id: "mbp", frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: CGRect(x: 0, y: 33, width: 1512, height: 949))
private let ext = ScreenInfo(id: "ext", frame: CGRect(x: 1512, y: 0, width: 3840, height: 2160), visibleFrame: CGRect(x: 1512, y: 25, width: 3840, height: 2135))
private let both = [mbp, ext]

@Test func openEdgesSnap() {
    #expect(edgeRegion(at: CGPoint(x: 2, y: 500), on: mbp, allScreens: both, strip: nil) == .left)
    #expect(edgeRegion(at: CGPoint(x: 5350, y: 1000), on: ext, allScreens: both, strip: nil) == .right)
    #expect(edgeRegion(at: CGPoint(x: 5350, y: 3), on: ext, allScreens: both, strip: nil) == .topRight)
    #expect(edgeRegion(at: CGPoint(x: 5350, y: 2150), on: ext, allScreens: both, strip: nil) == .bottomRight)
    #expect(edgeRegion(at: CGPoint(x: 3000, y: 1), on: ext, allScreens: both, strip: nil) == .top)
    #expect(edgeRegion(at: CGPoint(x: 3000, y: 2158), on: ext, allScreens: both, strip: nil) == nil)  // bottom edge alone
}

@Test func sharedEdgeDoesNotSnap() {
    #expect(edgeRegion(at: CGPoint(x: 1510, y: 500), on: mbp, allScreens: both, strip: nil) == nil)
    #expect(edgeRegion(at: CGPoint(x: 1513, y: 500), on: ext, allScreens: both, strip: nil) == nil)
}

@Test func partlySharedEdgeSnapsOnlyWhereOpen() {
    let lowExt = ScreenInfo(id: "ext", frame: CGRect(x: 1512, y: 300, width: 3840, height: 2160), visibleFrame: CGRect(x: 1512, y: 325, width: 3840, height: 2135))
    #expect(edgeRegion(at: CGPoint(x: 1510, y: 100), on: mbp, allScreens: [mbp, lowExt], strip: nil) == .right)
    #expect(edgeRegion(at: CGPoint(x: 1510, y: 500), on: mbp, allScreens: [mbp, lowExt], strip: nil) == nil)
}

@Test func topEdgeUnderStripDoesNotMaximise() {
    let strip = makeStrip(layouts: BuiltInLayouts.all, on: ext)   // spans x 2910...3954
    #expect(edgeRegion(at: CGPoint(x: 3000, y: 1), on: ext, allScreens: both, strip: strip) == nil)
    #expect(edgeRegion(at: CGPoint(x: 2000, y: 1), on: ext, allScreens: both, strip: strip) == .top)
}

@Test func stripHitWinsThenEdges() {
    let strip = makeStrip(layouts: BuiltInLayouts.all, on: ext)
    #expect(resolveTarget(at: CGPoint(x: 1512 + 1770, y: 120), screens: both, strip: strip) == SnapTarget(layoutID: "six-grid", zoneIndex: 3, screenID: "ext"))
    #expect(resolveTarget(at: CGPoint(x: 5350, y: 3), screens: both, strip: nil) == SnapTarget(layoutID: "quarters", zoneIndex: 1, screenID: "ext"))
}

@Test func targetFrameUsesScreenVisibleFrame() {
    #expect(targetFrame(for: SnapTarget(layoutID: "halves", zoneIndex: 1, screenID: "ext"), screens: both) == CGRect(x: 3432, y: 25, width: 1920, height: 2135))
    #expect(targetFrame(for: SnapTarget(layoutID: "nope", zoneIndex: 0, screenID: "ext"), screens: both) == nil)
}
