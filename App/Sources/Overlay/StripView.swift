import AppKit
import ArrangeCore

/// Draws the strip of layout thumbnails. Its frame is the strip's frame, so local
/// coordinates are global minus `strip.frame.origin`.
final class StripView: NSView {
    var strip: StripGeometry?
    var hovered: SnapTarget?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ dirtyRect: NSRect) {
        guard let strip else { return }
        let origin = strip.frame.origin
        func local(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: -origin.x, dy: -origin.y) }

        NSColor.black.withAlphaComponent(0.85).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()

        for thumbnail in strip.thumbnails {
            NSColor.white.withAlphaComponent(0.12).setFill()
            NSBezierPath(roundedRect: local(thumbnail.frame), xRadius: 4, yRadius: 4).fill()

            for (index, cell) in thumbnail.cells.enumerated() {
                let target = SnapTarget(layoutID: thumbnail.layoutID, zoneIndex: index, screenID: strip.screenID)
                (target == hovered ? NSColor.systemBlue : NSColor.white.withAlphaComponent(0.55)).setFill()
                NSBezierPath(roundedRect: local(cell).insetBy(dx: 1.5, dy: 1.5), xRadius: 2, yRadius: 2).fill()
            }
        }
    }
}
