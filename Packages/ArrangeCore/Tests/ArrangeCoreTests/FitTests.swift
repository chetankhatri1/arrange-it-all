import CoreGraphics
import Testing
import ArrangeCore

@Test func smallerWindowIsCentred() {
    #expect(fittedFrame(actualSize: CGSize(width: 400, height: 300), in: CGRect(x: 0, y: 0, width: 1000, height: 800)) == CGRect(x: 300, y: 250, width: 400, height: 300))
}

@Test func oversizedAxisAlignsToBoxEdge() {
    #expect(fittedFrame(actualSize: CGSize(width: 1200, height: 300), in: CGRect(x: 0, y: 0, width: 1000, height: 800)) == CGRect(x: 0, y: 250, width: 1200, height: 300))
}
