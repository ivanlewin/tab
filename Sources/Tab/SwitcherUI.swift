import AppKit

/// Floating panel that never takes focus from the frontmost app.
final class SwitcherPanel: NSPanel {
    init(level: NSWindow.Level = .popUpMenu) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        self.level = level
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

/// Small round button (close / minimize / full screen) shown on a tile under the mouse.
private final class HoverButton: NSView {
    private let onClick: () -> Void

    init(size: CGFloat, color: NSColor, symbol: String, help: String, onClick: @escaping () -> Void) {
        self.onClick = onClick
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        wantsLayer = true
        layer?.cornerRadius = size / 2
        layer?.backgroundColor = color.cgColor
        toolTip = help
        let image = NSImageView(frame: bounds.insetBy(dx: size * 0.22, dy: size * 0.22))
        image.image = NSImage(systemSymbolName: symbol, accessibilityDescription: help)?
            .withSymbolConfiguration(.init(pointSize: size * 0.5, weight: .bold))
        image.contentTintColor = NSColor.black.withAlphaComponent(0.65)
        addSubview(image)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(help)
    }

    required init?(coder: NSCoder) { fatalError() }
    override func mouseDown(with event: NSEvent) { onClick() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Red Dock-style badge: a number or text in a red capsule, or a small red dot for "•".
private final class AppBadgeView: NSView {
    init(text: String, height: CGFloat) {
        let isDot = text == "•"
        let label = NSTextField(labelWithString: isDot ? "" : text)
        label.font = .systemFont(ofSize: height * 0.62, weight: .semibold)
        label.textColor = .white
        label.alignment = .center
        label.sizeToFit()
        let h = isDot ? height * 0.6 : height
        let w = isDot ? h : max(h, label.frame.width + height * 0.55)
        super.init(frame: NSRect(x: 0, y: 0, width: w, height: h))
        wantsLayer = true
        layer?.backgroundColor = NSColor.systemRed.cgColor
        layer?.cornerRadius = h / 2
        shadow = NSShadow()
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.3
        layer?.shadowRadius = 1.5
        layer?.shadowOffset = CGSize(width: 0, height: -0.5)
        if !isDot {
            label.frame = NSRect(x: 0, y: (h - label.frame.height) / 2, width: w, height: label.frame.height)
            addSubview(label)
        }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError() }
}

/// One tile (or one row in the title list).
final class WindowCell: NSView {
    let windowID: CGWindowID
    /// A Handoff tile in the pinned section.
    let isPinned: Bool
    private let style: Style
    private let thumb = NSImageView()
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let subtitle = NSTextField(labelWithString: "")
    private let badge = NSTextField(labelWithString: "")
    private var buttons: [HoverButton] = []
    private var hasThumbnail = false
    private let isDimmed: Bool

    var onHover: (() -> Void)?
    var onClick: (() -> Void)?
    var isSelected = false { didSet { updateStyle() } }

    init(frame: NSRect, entry: WindowEntry, style: Style, scale: CGFloat, appBadge: String?,
         onAction: @escaping (SwitcherController.Action) -> Void) {
        windowID = entry.id
        isPinned = entry.handoff != nil
        self.style = style
        isDimmed = entry.isMinimized || entry.isHidden
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = (style == .titles ? 6 : 10) * scale

        icon.image = entry.icon
        icon.imageScaling = .scaleProportionallyUpOrDown
        for label in [title, subtitle] {
            label.lineBreakMode = .byTruncatingTail
            label.cell?.truncatesLastVisibleLine = true
        }
        title.stringValue = entry.displayTitle
        title.textColor = .labelColor
        subtitle.stringValue = entry.appName
        subtitle.textColor = .secondaryLabelColor
        let badgeText = entry.badge(showLocation: Settings.shared.spaceBadges)
        badge.stringValue = badgeText
        badge.isHidden = badgeText.isEmpty
        badge.font = .systemFont(ofSize: 10, weight: .semibold)

        switch style {
        case .thumbnails: layoutThumbnail(scale: scale)
        case .icons: layoutIcon(scale: scale)
        case .titles: layoutRow(scale: scale)
        }
        [thumb, icon, title, subtitle, badge].forEach(addSubview)

        if let appBadge { addAppBadge(appBadge, scale: scale) }

        if Settings.shared.hoverButtons && entry.handoff == nil {
            addHoverButtons(entry: entry, scale: scale, onAction: onAction)
        }

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        let notifications = appBadge.map { $0 == "•" ? "new notifications" : "\($0) notifications" } ?? ""
        setAccessibilityLabel(accessibilityText(entry, badge: [badgeText, notifications].filter { !$0.isEmpty }.joined(separator: ", ")))
        updateStyle()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func accessibilityText(_ entry: WindowEntry, badge: String) -> String {
        [entry.appName, entry.title, badge].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    // MARK: Layouts

    private func layoutThumbnail(scale: CGFloat) {
        let pad = 8 * scale, iconSize = 18 * scale, rowHeight = 22 * scale
        icon.frame = NSRect(x: pad, y: pad + (rowHeight - iconSize) / 2, width: iconSize, height: iconSize)
        title.frame = NSRect(x: pad + iconSize + 6, y: pad, width: frame.width - 2 * pad - iconSize - 6, height: rowHeight)
        title.font = .systemFont(ofSize: 12 * max(scale, 0.85), weight: .medium)
        title.toolTip = "\(subtitle.stringValue) — \(title.stringValue)"
        subtitle.isHidden = true
        thumb.frame = NSRect(x: pad, y: pad + rowHeight + 4, width: frame.width - 2 * pad, height: frame.height - 2 * pad - rowHeight - 4)
        thumb.imageScaling = .scaleProportionallyUpOrDown
        thumb.wantsLayer = true
        thumb.layer?.cornerRadius = 4
        thumb.layer?.masksToBounds = true
        placeBadge(topLeftOf: thumb.frame)
        setThumbnail(ThumbnailStore.shared.cache[windowID], fallback: icon.image)
    }

    private func layoutIcon(scale: CGFloat) {
        let pad = 8 * scale, iconSize = 64 * scale, rowHeight = 18 * scale
        icon.frame = NSRect(x: (frame.width - iconSize) / 2, y: frame.height - pad - iconSize - 6 * scale, width: iconSize, height: iconSize)
        icon.alphaValue = isDimmed ? 0.55 : 1
        title.frame = NSRect(x: pad, y: pad, width: frame.width - 2 * pad, height: rowHeight)
        title.font = .systemFont(ofSize: 11 * max(scale, 0.85), weight: .medium)
        title.alignment = .center
        title.toolTip = "\(subtitle.stringValue) — \(title.stringValue)"
        subtitle.isHidden = true
        thumb.isHidden = true
        if !badge.isHidden {
            badge.font = .systemFont(ofSize: 9, weight: .semibold)
            badge.sizeToFit()
            badge.frame.size.width = min(badge.frame.width, frame.width - 8)
            badge.frame.origin = NSPoint(x: (frame.width - badge.frame.width) / 2, y: pad + rowHeight + 2)
            styleBadge()
        }
    }

    private func layoutRow(scale: CGFloat) {
        let pad = 10 * scale, iconSize = 20 * scale
        icon.frame = NSRect(x: pad, y: (frame.height - iconSize) / 2, width: iconSize, height: iconSize)
        icon.alphaValue = isDimmed ? 0.55 : 1
        thumb.isHidden = true
        badge.sizeToFit()
        styleBadge()
        let badgeWidth = badge.isHidden ? 0 : badge.frame.width + 8
        let appWidth = min(160 * scale, frame.width * 0.3)
        let textX = icon.frame.maxX + 8
        let textHeight = 18 * scale
        let y = (frame.height - textHeight) / 2
        title.font = .systemFont(ofSize: 13 * max(scale, 0.85), weight: .medium)
        title.frame = NSRect(x: textX, y: y, width: frame.width - textX - appWidth - badgeWidth - 2 * pad, height: textHeight)
        subtitle.font = .systemFont(ofSize: 12 * max(scale, 0.85))
        subtitle.alignment = .right
        subtitle.frame = NSRect(x: frame.width - pad - appWidth, y: y, width: appWidth, height: textHeight)
        badge.frame.origin = NSPoint(x: title.frame.maxX + 6, y: (frame.height - badge.frame.height) / 2)
        if isDimmed { title.textColor = .secondaryLabelColor }
    }

    private func placeBadge(topLeftOf rect: NSRect) {
        badge.sizeToFit()
        badge.frame.size.width = min(badge.frame.width, rect.width - 8)
        badge.frame.origin = NSPoint(x: rect.minX + 4, y: rect.maxY - badge.frame.height - 4)
        styleBadge()
    }

    private func styleBadge() {
        badge.textColor = .white
        badge.drawsBackground = true
        badge.backgroundColor = NSColor.black.withAlphaComponent(0.6)
    }

    private func addAppBadge(_ text: String, scale: CGFloat) {
        let view: AppBadgeView
        switch style {
        case .thumbnails:
            // Top-right corner of the tile (the hover buttons use the top-left corner).
            view = AppBadgeView(text: text, height: max(16, 20 * scale))
            view.frame.origin = NSPoint(x: frame.width - view.frame.width - 4, y: frame.height - view.frame.height - 4)
        case .icons:
            view = AppBadgeView(text: text, height: max(16, 20 * scale))
            view.frame.origin = NSPoint(x: min(icon.frame.maxX - view.frame.width * 0.6, frame.width - view.frame.width - 2),
                                        y: icon.frame.maxY - view.frame.height * 0.75)
        case .titles:
            view = AppBadgeView(text: text, height: max(12, 14 * scale))
            view.frame.origin = NSPoint(x: icon.frame.maxX - view.frame.width * 0.6, y: icon.frame.maxY - view.frame.height * 0.7)
        }
        addSubview(view)
    }

    private func addHoverButtons(entry: WindowEntry, scale: CGFloat, onAction: @escaping (SwitcherController.Action) -> Void) {
        let size = max(14, 16 * scale)
        let specs: [(NSColor, String, String, SwitcherController.Action)] = [
            (.systemRed, "xmark", "Close window", .close),
            (.systemYellow, "minus", "Minimize window", .minimize),
            (.systemGreen, entry.isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
             entry.isFullScreen ? "Exit full screen" : "Full screen", .fullScreen),
        ]
        for (i, spec) in specs.enumerated() {
            let button = HoverButton(size: size, color: spec.0, symbol: spec.1, help: spec.2) { onAction(spec.3) }
            switch style {
            case .titles:
                button.frame.origin = NSPoint(x: frame.width - CGFloat(3 - i) * (size + 6), y: (frame.height - size) / 2)
            default:
                button.frame.origin = NSPoint(x: 6 + CGFloat(i) * (size + 5), y: frame.height - size - 6)
            }
            button.isHidden = true
            addSubview(button)
            buttons.append(button)
        }
    }

    // MARK: State

    func setThumbnail(_ image: NSImage?, fallback: NSImage? = nil) {
        guard style == .thumbnails else { return }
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
        layer?.borderWidth = isSelected && style != .titles ? 2 : 0
        layer?.borderColor = NSColor.controlAccentColor.cgColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        // Selection follows mouseMoved (not mouseEntered): the panel can open under a still cursor without stealing it.
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        buttons.forEach { $0.isHidden = false }
        onHover?()
    }
    override func mouseExited(with event: NSEvent) { buttons.forEach { $0.isHidden = true } }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class SwitcherUI {
    private let panel = SwitcherPanel()
    private let background = NSVisualEffectView()
    private let searchLabel = NSTextField(labelWithString: "")
    private let emptyLabel = NSTextField(labelWithString: "No windows match.")
    private let separator = NSView()
    private var cells: [WindowCell] = []

    var onHover: ((Int) -> Void)?
    var onClick: ((Int) -> Void)?
    var onAction: ((Int, SwitcherController.Action) -> Void)?
    private(set) var thumbnailPixels: CGFloat = 480
    /// Bundle id → Dock badge text. Set by the controller when the switcher opens.
    var dockBadges: [String: String] = [:]

    var isVisible: Bool { panel.isVisible }
    var windowNumber: Int { panel.windowNumber }

    init() {
        background.state = .active
        background.blendingMode = .behindWindow
        background.wantsLayer = true
        background.layer?.cornerRadius = 18
        background.layer?.masksToBounds = true
        panel.contentView = background
        searchLabel.font = .systemFont(ofSize: 15, weight: .medium)
        searchLabel.lineBreakMode = .byTruncatingHead
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        background.addSubview(searchLabel)
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.separatorColor.cgColor
        background.addSubview(separator)
        background.addSubview(emptyLabel)
    }

    /// `search` is the query while search mode is on, else nil.
    func show(_ entries: [WindowEntry], selected: Int, search: String?) {
        guard let screen = NSScreen.withMouse else { return }
        let settings = Settings.shared
        let style = settings.style
        let area = screen.visibleFrame
        let maxWidth = area.width * 0.9, maxHeight = area.height * 0.85
        let pad: CGFloat = 16, gap: CGFloat = style == .titles ? 2 : 8
        let searchHeight: CGFloat = search == nil ? 0 : 36
        // Handoff items come first in `entries` and are pinned in their own section:
        // a column on the left (a block on top for the title list), with a divider line.
        let pinned = entries.prefix { $0.handoff != nil }.count
        let count = max(entries.count - pinned, 1)
        let sideBySide = style != .titles

        background.material = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? .windowBackground : .hudWindow

        // Shrink tiles until every window fits on the screen.
        let base: CGSize = switch style {
        case .thumbnails: CGSize(width: 240, height: 190)
        case .icons: CGSize(width: 120, height: 118)
        case .titles: CGSize(width: 640, height: 34)
        }
        var scale = CGFloat(settings.tileScale), cols = 1, rows = 1
        var cellW: CGFloat = 0, cellH: CGFloat = 0
        var sideWidth: CGFloat = 0, topHeight: CGFloat = 0, contentHeight: CGFloat = 0
        while true {
            cellW = min(base.width * scale, maxWidth - 2 * pad); cellH = base.height * scale
            let pinnedHeight = pinned > 0 ? CGFloat(pinned) * cellH + CGFloat(pinned - 1) * gap : 0
            sideWidth = pinned > 0 && sideBySide ? cellW + 2 * gap + 1 : 0
            topHeight = pinned > 0 && !sideBySide ? pinnedHeight + 2 * gap + 1 : 0
            cols = style == .titles ? 1 : max(1, min(count, Int((maxWidth - 2 * pad - sideWidth + gap) / (cellW + gap))))
            rows = Int(ceil(Double(count) / Double(cols)))
            let gridHeight = CGFloat(rows) * cellH + CGFloat(rows - 1) * gap
            contentHeight = topHeight + max(gridHeight, sideBySide ? pinnedHeight : 0)
            if 2 * pad + searchHeight + contentHeight <= maxHeight || scale <= 0.45 { break }
            scale -= 0.1
        }
        let gridWidth = CGFloat(cols) * cellW + CGFloat(cols - 1) * gap
        let width = 2 * pad + max(sideWidth + gridWidth, search == nil ? 0 : 360)
        if entries.isEmpty { contentHeight = 40 }
        let height = 2 * pad + searchHeight + contentHeight
        thumbnailPixels = cellW * screen.backingScaleFactor

        searchLabel.isHidden = search == nil
        if let search {
            searchLabel.stringValue = search.isEmpty ? "Type to search windows…" : "🔍 \(search)"
            searchLabel.textColor = search.isEmpty ? .secondaryLabelColor : .labelColor
            searchLabel.frame = NSRect(x: pad + 4, y: height - pad - 26, width: width - 2 * pad - 8, height: 22)
        }
        emptyLabel.isHidden = !entries.isEmpty
        emptyLabel.frame = NSRect(x: pad, y: pad + 10, width: width - 2 * pad, height: 20)

        cells.forEach { $0.removeFromSuperview() }
        let contentLeft = (width - sideWidth - gridWidth) / 2
        let contentTop = height - pad - searchHeight
        let gridLeft = contentLeft + sideWidth
        let windowCount = entries.count - pinned
        separator.isHidden = pinned == 0
        if pinned > 0 {
            separator.frame = sideBySide
                ? NSRect(x: contentLeft + cellW + gap, y: contentTop - contentHeight, width: 1, height: contentHeight)
                : NSRect(x: contentLeft, y: contentTop - topHeight + gap, width: gridWidth, height: 1)
        }
        cells = entries.enumerated().map { index, entry in
            let x: CGFloat, y: CGFloat
            if index < pinned {
                x = contentLeft
                y = contentTop - CGFloat(index + 1) * cellH - CGFloat(index) * gap
            } else {
                let i = index - pinned
                let row = i / cols, col = i % cols
                let inThisRow = row == rows - 1 ? windowCount - row * cols : cols
                let centering = CGFloat(cols - inThisRow) * (cellW + gap) / 2
                x = gridLeft + centering + CGFloat(col) * (cellW + gap)
                y = contentTop - topHeight - CGFloat(row + 1) * cellH - CGFloat(row) * gap
            }
            let appBadge = settings.appBadges ? entry.bundleID.flatMap { dockBadges[$0] } : nil
            let cell = WindowCell(frame: NSRect(x: x, y: y, width: cellW, height: cellH), entry: entry, style: style,
                                  scale: scale, appBadge: appBadge) { [weak self] action in
                self?.onAction?(index, action)
            }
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
        if NSWorkspace.shared.isVoiceOverEnabled, cells.indices.contains(index), let text = cells[index].accessibilityLabel() {
            NSAccessibility.post(element: panel, notification: .announcementRequested,
                                 userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
    }

    /// The tile one row up (`direction` -1) or down (+1) from `index`, nearest by horizontal position,
    /// in the same section (pinned Handoff or windows). Nil if there is no row there or the panel is not shown.
    func tile(from index: Int, vertical direction: Int) -> Int? {
        guard cells.indices.contains(index) else { return nil }
        let current = cells[index]
        let here = current.frame
        // Cocoa y grows upwards: "down" means a smaller midY.
        let candidates = cells.enumerated().filter { _, cell in
            cell.isPinned == current.isPinned &&
                (direction > 0 ? cell.frame.midY < here.midY - 1 : cell.frame.midY > here.midY + 1)
        }
        let rowYs = candidates.map(\.element.frame.midY)
        guard let rowY = direction > 0 ? rowYs.max() : rowYs.min() else { return nil }
        return candidates
            .filter { abs($0.element.frame.midY - rowY) < 1 }
            .min { abs($0.element.frame.midX - here.midX) < abs($1.element.frame.midX - here.midX) }?
            .offset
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
