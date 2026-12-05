import CoreGraphics

/// Sizes for the layout strip, in points.
public struct StripMetrics: Equatable, Sendable {
    public var thumbnailWidth: CGFloat = 160
    public var spacing: CGFloat = 12
    public var padding: CGFloat = 12
    public var topInset: CGFloat = 24
    public var maxWidthFraction: CGFloat = 0.9
    public var cellInset: CGFloat = 4

    public static let standard = StripMetrics()

    public init() {}
}

/// One layout's thumbnail in the strip. `cells` follow the layout's zone order.
public struct StripThumbnail: Equatable, Sendable {
    public let layoutID: String
    public let frame: CGRect
    public let cells: [CGRect]
}

/// The strip as laid out on one screen, in global top-left coordinates.
public struct StripGeometry: Equatable, Sendable {
    public let screenID: String
    public let frame: CGRect
    public let thumbnails: [StripThumbnail]
}

/// A box to snap a window into: zone `zoneIndex` of layout `layoutID` on screen `screenID`.
public struct SnapTarget: Equatable, Sendable {
    public let layoutID: String
    public let zoneIndex: Int
    public let screenID: String

    public init(layoutID: String, zoneIndex: Int, screenID: String) {
        self.layoutID = layoutID
        self.zoneIndex = zoneIndex
        self.screenID = screenID
    }
}

/// Lays out the strip at the top-centre of `screen`'s visible area, with thumbnails drawn
/// to the screen's proportions. Thumbnails shrink if the strip would be too wide.
public func makeStrip(layouts: [Layout], on screen: ScreenInfo, metrics: StripMetrics = .standard) -> StripGeometry {
    let area = screen.visibleFrame
    let count = CGFloat(layouts.count)
    let fixedWidth = 2 * metrics.padding + max(count - 1, 0) * metrics.spacing
    let widthLimit = metrics.maxWidthFraction * area.width

    var thumbnailWidth = metrics.thumbnailWidth
    if fixedWidth + count * thumbnailWidth > widthLimit, count > 0 {
        thumbnailWidth = ((widthLimit - fixedWidth) / count).rounded(.down)
    }
    let thumbnailHeight = (thumbnailWidth * area.height / area.width).rounded()

    let stripWidth = fixedWidth + count * thumbnailWidth
    let stripHeight = 2 * metrics.padding + thumbnailHeight
    let stripX = (area.midX - stripWidth / 2).rounded()
    let stripY = area.minY + metrics.topInset

    let thumbnails = layouts.enumerated().map { index, layout in
        let frame = CGRect(
            x: stripX + metrics.padding + CGFloat(index) * (thumbnailWidth + metrics.spacing),
            y: stripY + metrics.padding,
            width: thumbnailWidth,
            height: thumbnailHeight
        )
        let cellArea = frame.insetBy(dx: metrics.cellInset, dy: metrics.cellInset)
        let cells = layout.zones.map { zoneFrame($0, in: layout, on: cellArea, gap: 0) }
        return StripThumbnail(layoutID: layout.id, frame: frame, cells: cells)
    }

    return StripGeometry(
        screenID: screen.id,
        frame: CGRect(x: stripX, y: stripY, width: stripWidth, height: stripHeight),
        thumbnails: thumbnails
    )
}

/// The box under `point`, if it is over a thumbnail. Points in a thumbnail's margin are
/// clamped into its cells, so there are no dead spots inside a thumbnail.
public func hitTest(_ point: CGPoint, in strip: StripGeometry) -> SnapTarget? {
    guard let thumbnail = strip.thumbnails.first(where: { $0.frame.contains(point) }) else {
        return nil
    }
    let cellArea = thumbnail.cells.reduce(CGRect.null) { $0.union($1) }
    guard !cellArea.isNull else { return nil }

    // CGRect.contains excludes the max edges, so clamp to just inside them.
    let clamped = CGPoint(
        x: min(max(point.x, cellArea.minX), cellArea.maxX - 0.5),
        y: min(max(point.y, cellArea.minY), cellArea.maxY - 0.5)
    )
    guard let zoneIndex = thumbnail.cells.firstIndex(where: { $0.contains(clamped) }) else {
        return nil
    }
    return SnapTarget(layoutID: thumbnail.layoutID, zoneIndex: zoneIndex, screenID: strip.screenID)
}
