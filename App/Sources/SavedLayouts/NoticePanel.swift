import AppKit

/// A short message at the top centre of the main screen that fades out after 4 seconds.
/// It never takes focus or clicks. A new notice replaces the current one.
@MainActor
final class NoticePanel {
    private let panel: NSPanel
    private let label = NSTextField(wrappingLabelWithString: "")
    private var hideTask: Task<Void, Never>?

    private static let padding: CGFloat = 12
    private static let maxTextWidth: CGFloat = 520

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let background = NSView()
        background.wantsLayer = true
        background.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
        background.layer?.cornerRadius = 10
        panel.contentView = background

        label.textColor = .white
        label.font = .systemFont(ofSize: 13)
        label.preferredMaxLayoutWidth = Self.maxTextWidth
        background.addSubview(label)
    }

    func show(_ text: String) {
        hideTask?.cancel()
        guard let screen = NSScreen.screens.first else { return }

        label.stringValue = text
        let textSize = label.fittingSize
        label.frame = CGRect(x: Self.padding, y: Self.padding, width: textSize.width, height: textSize.height)
        let size = CGSize(width: textSize.width + 2 * Self.padding, height: textSize.height + 2 * Self.padding)
        let visible = screen.visibleFrame
        panel.setFrame(CGRect(x: (visible.midX - size.width / 2).rounded(), y: visible.maxY - size.height - 12,
                              width: size.width, height: size.height), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard let self, !Task.isCancelled else { return }
            await NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.3
                self.panel.animator().alphaValue = 0
            }
            guard !Task.isCancelled else { return }
            self.panel.orderOut(nil)
        }
    }
}
