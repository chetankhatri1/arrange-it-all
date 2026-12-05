import AppKit
import ArrangeCore

/// Shows the layout strip and the snap preview in one reused, click-through panel that
/// covers the screen under the cursor. It never takes focus.
@MainActor
final class OverlayController {
    private let panel: NSPanel
    private let stripView = StripView()
    private let previewView = PreviewView()
    /// Top-left of the panel's screen, in global top-left coordinates.
    private var screenOrigin: CGPoint = .zero

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false   // this app is never active
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none

        let content = FlippedView()
        content.wantsLayer = true
        content.addSubview(previewView)
        content.addSubview(stripView)   // the strip draws above the preview
        panel.contentView = content
    }

    /// Covers `screen` and, if given, slides the strip in. A nil strip shows only the preview.
    func show(strip: StripGeometry?, on screen: ScreenInfo) {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.maxY
        screenOrigin = screen.frame.origin
        panel.setFrame(CoordinateSpace.flip(screen.frame, primaryScreenHeight: primaryHeight), display: false)

        previewView.isHidden = true
        stripView.hovered = nil
        stripView.strip = strip
        stripView.isHidden = strip == nil
        panel.orderFrontRegardless()

        guard let strip else { return }
        let finalFrame = local(strip.frame)
        stripView.frame = finalFrame.offsetBy(dx: 0, dy: -8)
        stripView.alphaValue = 0
        stripView.needsDisplay = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.1
            stripView.animator().frame = finalFrame
            stripView.animator().alphaValue = 1
        }
    }

    /// Highlights `hovered` in the strip and draws `preview` (global top-left coordinates).
    func update(hovered: SnapTarget?, preview: CGRect?) {
        if stripView.hovered != hovered {
            stripView.hovered = hovered
            stripView.needsDisplay = true
        }
        if let preview {
            previewView.frame = local(preview)
            previewView.isHidden = false
        } else {
            previewView.isHidden = true
        }
    }

    /// Hides everything. Cheap and safe to call at any time; the panel is kept for reuse.
    func hide() {
        panel.orderOut(nil)
        previewView.isHidden = true
        stripView.hovered = nil
    }

    private func local(_ rect: CGRect) -> CGRect {
        rect.offsetBy(dx: -screenOrigin.x, dy: -screenOrigin.y)
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
