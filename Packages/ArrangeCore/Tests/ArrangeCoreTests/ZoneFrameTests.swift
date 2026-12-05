import CoreGraphics
import Testing
import ArrangeCore

@Test func sixGridBottomRightOn43() {
    let area = CGRect(x: 0, y: 25, width: 3840, height: 2135)
    let six = BuiltInLayouts.sixGrid
    #expect(zoneFrame(six.zones[5], in: six, on: area) == CGRect(x: 2560, y: 1093, width: 1280, height: 1067))
    #expect(zoneFrame(six.zones[0], in: six, on: area) == CGRect(x: 0, y: 25, width: 1280, height: 1068))
}

@Test func mainSideOnOffsetVisibleFrame() {   // Dock on the left
    let area = CGRect(x: 80, y: 25, width: 3760, height: 2135)
    let ms = BuiltInLayouts.mainSide
    #expect(zoneFrame(ms.zones[0], in: ms, on: area) == CGRect(x: 80, y: 25, width: 2507, height: 2135))
    #expect(zoneFrame(ms.zones[1], in: ms, on: area) == CGRect(x: 2587, y: 25, width: 1253, height: 2135))
}

@Test func gapAppliesOutsideAndBetween() {
    let area = CGRect(x: 0, y: 0, width: 1000, height: 500)
    let h = BuiltInLayouts.halves
    #expect(zoneFrame(h.zones[0], in: h, on: area, gap: 10) == CGRect(x: 10, y: 10, width: 485, height: 480))
    #expect(zoneFrame(h.zones[1], in: h, on: area, gap: 10) == CGRect(x: 505, y: 10, width: 485, height: 480))
}

@Test func builtInLayoutsAreValid() {
    #expect(BuiltInLayouts.all.map(\.id) == ["halves", "thirds", "six-grid", "main-side", "quarters", "full-screen"])
    for layout in BuiltInLayouts.all {
        for z in layout.zones {
            #expect(z.column + z.columnSpan <= layout.columns && z.row + z.rowSpan <= layout.rows)
        }
    }
    #expect(BuiltInLayouts.layout(id: "six-grid") == BuiltInLayouts.sixGrid)
}
