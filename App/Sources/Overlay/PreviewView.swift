import AppKit

/// The blue box showing where the window will land. Its frame is the target frame; it is
/// drawn with layer properties only, so moving it costs no redraw.
final class PreviewView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        isHidden = true
        needsDisplay = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        layer.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.32).cgColor
        layer.borderColor = NSColor.systemBlue.cgColor
        layer.borderWidth = 2
        layer.cornerRadius = 6
    }
}
