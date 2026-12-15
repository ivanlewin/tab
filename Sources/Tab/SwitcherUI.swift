import AppKit

/// Floating panel that never takes focus from the frontmost app.
final class SwitcherPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// One tile: preview, app icon, title, and a badge for minimized/hidden windows.
final class WindowCell: NSView {
    let windowID: CGWindowID
    private let thumb = NSImageView()
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let badge = NSTextField(labelWithString: "")
    private var hasThumbnail = false
    private var isDimmed = false

    var onHover: (() -> Void)?
    var onClick: (() -> Void)?
    var isSelected = false { didSet { updateStyle() } }

    init(frame: NSRect, entry: WindowEntry, scale: CGFloat) {
        windowID = entry.id
        isDimmed = entry.isMinimized || entry.isHidden
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10 * scale

        let pad = 8 * scale, iconSize = 18 * scale, rowHeight = 22 * scale
        icon.frame = NSRect(x: pad, y: pad + (rowHeight - iconSize) / 2, width: iconSize, height: iconSize)
        icon.image = entry.app.icon
        icon.imageScaling = .scaleProportionallyUpOrDown

        title.frame = NSRect(x: pad + iconSize + 6, y: pad, width: frame.width - 2 * pad - iconSize - 6, height: rowHeight)
        title.stringValue = entry.displayTitle
        title.font = .systemFont(ofSize: 12 * max(scale, 0.85), weight: .medium)
        title.textColor = .labelColor
        title.lineBreakMode = .byTruncatingTail
        title.cell?.truncatesLastVisibleLine = true
        title.toolTip = "\(entry.appName) — \(entry.displayTitle)"

        thumb.frame = NSRect(x: pad, y: pad + rowHeight + 4, width: frame.width - 2 * pad, height: frame.height - 2 * pad - rowHeight - 4)
        thumb.imageScaling = .scaleProportionallyUpOrDown
        thumb.wantsLayer = true
        thumb.layer?.cornerRadius = 4
        thumb.layer?.masksToBounds = true

        let badgeText = entry.badge(showLocation: Settings.shared.spaceBadges)
        badge.stringValue = badgeText
        badge.isHidden = badgeText.isEmpty
        badge.font = .systemFont(ofSize: 10, weight: .semibold)
        badge.textColor = .white
        badge.drawsBackground = true
        badge.backgroundColor = NSColor.black.withAlphaComponent(0.6)
        badge.sizeToFit()
        badge.frame.origin = NSPoint(x: thumb.frame.minX + 4, y: thumb.frame.maxY - badge.frame.height - 4)

        [thumb, icon, title, badge].forEach(addSubview)
        setThumbnail(ThumbnailStore.shared.cache[entry.id], fallback: entry.app.icon)
        updateStyle()
    }

    required init?(coder: NSCoder) { fatalError() }

    func setThumbnail(_ image: NSImage?, fallback: NSImage? = nil) {
        if let image {
            thumb.image = image
            hasThumbnail = true
        } else if !hasThumbnail {
            thumb.image = fallback // Big app icon until a preview exists.
        }
        thumb.alphaValue = isDimmed ? 0.55 : 1
    }

    private func updateStyle() {
        layer?.backgroundColor = isSelected ? NSColor.selectedContentBackgroundColor.withAlphaComponent(0.45).cgColor : NSColor.clear.cgColor
        layer?.borderWidth = isSelected ? 2 : 0
        layer?.borderColor = NSColor.controlAccentColor.cgColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        // mouseMoved (not mouseEntered): the panel can open under a still cursor without stealing the selection.
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) { onHover?() }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class SwitcherUI {
    private let panel = SwitcherPanel()
    private let background = NSVisualEffectView()
    private var cells: [WindowCell] = []

    var onHover: ((Int) -> Void)?
    var onClick: ((Int) -> Void)?
    private(set) var thumbnailPixels: CGFloat = 400

    var isVisible: Bool { panel.isVisible }

    init() {
        background.material = .hudWindow
        background.state = .active
        background.blendingMode = .behindWindow
        background.wantsLayer = true
        background.layer?.cornerRadius = 18
        background.layer?.masksToBounds = true
        panel.contentView = background
    }

    func show(_ entries: [WindowEntry], selected: Int) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let maxWidth = area.width * 0.9, maxHeight = area.height * 0.85
        let pad: CGFloat = 16, gap: CGFloat = 8

        // Shrink tiles until every window fits on the screen.
        var scale: CGFloat = 1, cols = 1, rows = 1
        var cellW: CGFloat = 0, cellH: CGFloat = 0
        while true {
            cellW = 240 * scale; cellH = 190 * scale
            cols = max(1, min(entries.count, Int((maxWidth - 2 * pad + gap) / (cellW + gap))))
            rows = Int(ceil(Double(entries.count) / Double(cols)))
            let height = 2 * pad + CGFloat(rows) * cellH + CGFloat(rows - 1) * gap
            if height <= maxHeight || scale <= 0.45 { break }
            scale -= 0.1
        }
        let width = 2 * pad + CGFloat(cols) * cellW + CGFloat(cols - 1) * gap
        let height = 2 * pad + CGFloat(rows) * cellH + CGFloat(rows - 1) * gap
        thumbnailPixels = cellW * screen.backingScaleFactor

        cells.forEach { $0.removeFromSuperview() }
        cells = entries.enumerated().map { index, entry in
            let row = index / cols, col = index % cols
            let inThisRow = row == rows - 1 ? entries.count - row * cols : cols
            let centering = CGFloat(cols - inThisRow) * (cellW + gap) / 2
            let x = pad + centering + CGFloat(col) * (cellW + gap)
            let y = height - pad - CGFloat(row + 1) * cellH - CGFloat(row) * gap
            let cell = WindowCell(frame: NSRect(x: x, y: y, width: cellW, height: cellH), entry: entry, scale: scale)
            cell.onHover = { [weak self] in self?.onHover?(index) }
            cell.onClick = { [weak self] in self?.onClick?(index) }
            background.addSubview(cell)
            return cell
        }
        select(selected)

        panel.setFrame(NSRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height), display: true)
        panel.orderFrontRegardless()
    }

    func select(_ index: Int) {
        for (i, cell) in cells.enumerated() { cell.isSelected = i == index }
    }

    func setThumbnail(_ id: CGWindowID, _ image: NSImage) {
        cells.first { $0.windowID == id }?.setThumbnail(image)
    }

    func hide() {
        panel.orderOut(nil)
        cells.forEach { $0.removeFromSuperview() }
        cells = []
    }
}
