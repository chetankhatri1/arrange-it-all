import CoreGraphics

/// What a drop at `point` would snap to: a box in the strip if the point is over one,
/// otherwise the edge region of the screen under the point.
public func resolveTarget(at point: CGPoint, screens: [ScreenInfo], strip: StripGeometry?) -> SnapTarget? {
    if let strip, let hit = hitTest(point, in: strip) {
        return hit
    }
    guard let screen = screenContaining(point, in: screens),
          let region = edgeRegion(at: point, on: screen, allScreens: screens, strip: strip)
    else {
        return nil
    }
    return SnapTarget(layoutID: region.layoutID, zoneIndex: region.zoneIndex, screenID: screen.id)
}

/// The window frame for `target`, or nil if its layout, screen or box is unknown.
public func targetFrame(for target: SnapTarget, screens: [ScreenInfo], gap: CGFloat = 0) -> CGRect? {
    guard let layout = BuiltInLayouts.layout(id: target.layoutID),
          let screen = screens.first(where: { $0.id == target.screenID }),
          layout.zones.indices.contains(target.zoneIndex)
    else {
        return nil
    }
    return zoneFrame(layout.zones[target.zoneIndex], in: layout, on: screen.visibleFrame, gap: gap)
}
