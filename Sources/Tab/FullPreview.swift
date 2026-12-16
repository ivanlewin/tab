import AppKit

/// Shows the selected window at its real position and size, below the switcher panel.
final class FullPreview {
    private let panel = SwitcherPanel(level: NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1))
    private let imageView = NSImageView()
    private var windowID: CGWindowID?
    private var hasFullImage = false

    init() {
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        imageView.imageScaling = .scaleAxesIndependently
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = 10
        imageView.layer?.masksToBounds = true
        panel.contentView = imageView
    }

    func show(_ entry: WindowEntry, below switcherWindow: Int) {
        guard entry.handoff == nil, !entry.isMinimized, !entry.isHidden, let primary = NSScreen.screens.first else { hide(); return }
        if windowID != entry.id {
            windowID = entry.id
            hasFullImage = false
            imageView.image = ThumbnailStore.shared.cache[entry.id] ?? entry.icon
        }
        let frame = entry.frame
        panel.setFrame(NSRect(x: frame.minX, y: primary.frame.height - frame.maxY, width: frame.width, height: frame.height), display: true)
        panel.order(.below, relativeTo: switcherWindow)

        // Sharp image for windows on the current Space (other Spaces cannot be captured).
        let id = entry.id
        let pixels = max(frame.width, frame.height) * (NSScreen.containing(cgRect: frame)?.screen.backingScaleFactor ?? 2)
        ThumbnailStore.shared.captureOne(id, maxPixels: pixels) { [weak self] image in
            guard let self, self.windowID == id else { return }
            self.hasFullImage = true
            self.imageView.image = image
        }
    }

    /// A new (small) preview arrived; use it until the sharp one is ready.
    func setImage(_ image: NSImage, for id: CGWindowID) {
        guard windowID == id, !hasFullImage else { return }
        imageView.image = image
    }

    func hide() {
        windowID = nil
        panel.orderOut(nil)
    }
}
