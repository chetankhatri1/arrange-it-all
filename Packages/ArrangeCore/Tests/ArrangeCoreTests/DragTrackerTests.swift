import CoreGraphics
import Testing
import ArrangeCore

private let start = CGRect(x: 0, y: 0, width: 800, height: 600)

@Test func windowMoveShowsOverlayAfterThreshold() {
    var t = DragTracker()
    #expect(t.handle(.mouseDown(at: CGPoint(x: 100, y: 100), windowFrame: start)).isEmpty)
    #expect(t.handle(.mouseDragged(to: CGPoint(x: 105, y: 100), windowFrame: start.offsetBy(dx: 5, dy: 0))).isEmpty)
    #expect(t.handle(.mouseDragged(to: CGPoint(x: 113, y: 100), windowFrame: start.offsetBy(dx: 13, dy: 0))) == [.showOverlay, .updatePointer(CGPoint(x: 113, y: 100))])
    #expect(t.phase == .moving)
    #expect(t.handle(.mouseDragged(to: CGPoint(x: 200, y: 150), windowFrame: nil)) == [.updatePointer(CGPoint(x: 200, y: 150))])
}

@Test func mouseUpWhileMovingCommits() {
    var t = DragTracker()
    _ = t.handle(.mouseDown(at: .zero, windowFrame: start))
    _ = t.handle(.mouseDragged(to: CGPoint(x: 20, y: 0), windowFrame: start.offsetBy(dx: 20, dy: 0)))
    #expect(t.handle(.mouseUp(at: CGPoint(x: 30, y: 5))) == [.hideOverlay, .commit(at: CGPoint(x: 30, y: 5))])
    #expect(t.phase == .idle)
}

@Test func resizeNeverShowsOverlay() {
    var t = DragTracker()
    _ = t.handle(.mouseDown(at: .zero, windowFrame: start))
    #expect(t.handle(.mouseDragged(to: CGPoint(x: 40, y: 0), windowFrame: CGRect(x: 0, y: 0, width: 840, height: 600))).isEmpty)
    #expect(t.phase == .ignored)
    #expect(t.handle(.mouseUp(at: CGPoint(x: 40, y: 0))) == [.hideOverlay])
}

@Test func dragWithoutWindowMovementNeverShowsOverlay() {   // text selection, slider, file drag
    var t = DragTracker()
    _ = t.handle(.mouseDown(at: .zero, windowFrame: start))
    #expect(t.handle(.mouseDragged(to: CGPoint(x: 300, y: 0), windowFrame: start)).isEmpty)
    #expect(t.phase == .pressed(start: .zero, frame: start))
}

@Test func mouseDownNotOnWindowIsIgnored() {
    var t = DragTracker()
    _ = t.handle(.mouseDown(at: .zero, windowFrame: nil))
    #expect(t.phase == .ignored)
    #expect(t.handle(.mouseDragged(to: CGPoint(x: 300, y: 0), windowFrame: nil)).isEmpty)
}

@Test func escapeSuppressesUntilMouseUp() {
    var t = DragTracker()
    _ = t.handle(.mouseDown(at: .zero, windowFrame: start))
    _ = t.handle(.mouseDragged(to: CGPoint(x: 20, y: 0), windowFrame: start.offsetBy(dx: 20, dy: 0)))
    #expect(t.handle(.escape) == [.hideOverlay])
    #expect(t.handle(.mouseDragged(to: CGPoint(x: 60, y: 0), windowFrame: nil)).isEmpty)
    #expect(t.handle(.mouseUp(at: CGPoint(x: 60, y: 0))) == [.hideOverlay])
}

@Test func missedMouseUpIsRecovered() {
    var t = DragTracker()
    _ = t.handle(.mouseDown(at: .zero, windowFrame: start))
    _ = t.handle(.mouseDragged(to: CGPoint(x: 20, y: 0), windowFrame: start.offsetBy(dx: 20, dy: 0)))
    #expect(t.handle(.mouseDown(at: CGPoint(x: 5, y: 5), windowFrame: start)) == [.hideOverlay])
    #expect(t.phase == .pressed(start: CGPoint(x: 5, y: 5), frame: start))
}

@Test func mouseUpAlwaysHides() {
    var t = DragTracker()
    #expect(t.handle(.mouseUp(at: .zero)) == [.hideOverlay])
}
