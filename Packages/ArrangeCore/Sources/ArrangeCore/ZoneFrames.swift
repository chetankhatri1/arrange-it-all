import CoreGraphics

/// The frame of `zone` when `layout` divides `area`.
///
/// `gap` applies at the outer edges and between cells. Each edge is computed exactly and
/// rounded on its own, so neighbouring zones share an edge with no gap or overlap.
public func zoneFrame(_ zone: Zone, in layout: Layout, on area: CGRect, gap: CGFloat = 0) -> CGRect {
    let cellWidth = (area.width - gap * CGFloat(layout.columns + 1)) / CGFloat(layout.columns)
    let cellHeight = (area.height - gap * CGFloat(layout.rows + 1)) / CGFloat(layout.rows)

    let exactMinX = area.minX + gap + CGFloat(zone.column) * (cellWidth + gap)
    let exactMaxX = exactMinX + CGFloat(zone.columnSpan) * cellWidth + CGFloat(zone.columnSpan - 1) * gap
    let exactMinY = area.minY + gap + CGFloat(zone.row) * (cellHeight + gap)
    let exactMaxY = exactMinY + CGFloat(zone.rowSpan) * cellHeight + CGFloat(zone.rowSpan - 1) * gap

    let minX = exactMinX.rounded(.toNearestOrAwayFromZero)
    let maxX = exactMaxX.rounded(.toNearestOrAwayFromZero)
    let minY = exactMinY.rounded(.toNearestOrAwayFromZero)
    let maxY = exactMaxY.rounded(.toNearestOrAwayFromZero)
    return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
}
