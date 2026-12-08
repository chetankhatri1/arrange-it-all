import CoreGraphics
import Testing
import ArrangeCore

private let laptopVisible = CGRect(x: 0, y: 39, width: 1800, height: 1130)   // maxY 1169

@Test func smallerWindowIsCentred() {
    #expect(fittedFrame(actualSize: CGSize(width: 400, height: 300), in: CGRect(x: 0, y: 0, width: 1000, height: 800), within: CGRect(x: 0, y: 0, width: 1000, height: 800)) == CGRect(x: 300, y: 250, width: 400, height: 300))
}

@Test func oversizedAxisAlignsToBoxEdge() {
    #expect(fittedFrame(actualSize: CGSize(width: 1200, height: 300), in: CGRect(x: 0, y: 0, width: 1000, height: 800), within: CGRect(x: 0, y: 0, width: 2000, height: 800)) == CGRect(x: 0, y: 250, width: 1200, height: 300))
}

@Test func oversizedWindowStaysOnScreenInRightThird() {   // System Settings-sized window, right third of the laptop
    #expect(fittedFrame(actualSize: CGSize(width: 715, height: 600), in: CGRect(x: 1200, y: 39, width: 600, height: 1130), within: laptopVisible) == CGRect(x: 1085, y: 304, width: 715, height: 600))
}

@Test func oversizedWindowStaysAboveDockInBottomRow() {   // 6-grid bottom-right box of the laptop
    #expect(fittedFrame(actualSize: CGSize(width: 715, height: 600), in: CGRect(x: 1200, y: 604, width: 600, height: 565), within: laptopVisible) == CGRect(x: 1085, y: 569, width: 715, height: 600))
}

@Test func windowLargerThanScreenKeepsTitleBarVisible() {
    #expect(fittedFrame(actualSize: CGSize(width: 2000, height: 1300), in: CGRect(x: 0, y: 39, width: 900, height: 1130), within: laptopVisible) == CGRect(x: 0, y: 39, width: 2000, height: 1300))
}
