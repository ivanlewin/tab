import AppKit
import Carbon.HIToolbox

/// Runs one switcher session: open (shortcut or swipe), move, search, act, then switch or cancel.
final class SwitcherController {
    enum Action { case close, minimize, fullScreen, hideApp, quitApp }

    private enum Source {
        case keyboard(hold: CGEventFlags, key: Int)
        case gesture
    }

    private(set) var isOpen = false
    private var source: Source = .gesture
    /// The modifier key (or the fingers on the trackpad) is still down.
    private var held = false
    private var allEntries: [WindowEntry] = []   // After the shortcut filters, before search.
    private var entries: [WindowEntry] = []      // What the panel shows.
    private var selected = 0
    private var searching = false
    private var query = ""
    private let ui = SwitcherUI()
    private let preview = FullPreview()
    private var pendingShow: DispatchWorkItem?
    private var clickOutsideMonitor: Any?

    init() {
        ui.onHover = { [weak self] index in self?.setSelection(index) }
        ui.onClick = { [weak self] index in
            self?.setSelection(index)
            self?.commit()
        }
        ui.onAction = { [weak self] index, action in
            self?.setSelection(index)
            self?.perform(action)
        }
    }

    // MARK: Keyboard (called from the event tap on the main thread; return true to swallow)

    func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let flags = event.flags
        let key = Int(event.getIntegerValueField(.keyboardEventKeycode))

        switch type {
        case .flagsChanged:
            if isOpen, held, case .keyboard(let hold, _) = source, !flags.contains(hold) {
                held = false
                DispatchQueue.main.async { self.released() }
            }
            return false
        case .keyDown:
            if !isOpen {
                guard let shortcut = Settings.shared.enabledShortcuts.first(where: { Self.matches($0, key: key, flags: flags) })
                else { return false }
                isOpen = true
                held = true
                source = .keyboard(hold: shortcut.modifier.flag, key: shortcut.key.keyCode)
                let reverse = flags.contains(.maskShift)
                DispatchQueue.main.async { self.open(shortcut, reverse: reverse) }
                return true
            }
            let shift = flags.contains(.maskShift)
            let text = Self.characters(of: event)
            DispatchQueue.main.async { self.keyWhileOpen(key, shift: shift, text: text) }
            return true
        case .keyUp:
            return isOpen
        default:
            return false
        }
    }

    private static func matches(_ shortcut: Shortcut, key: Int, flags: CGEventFlags) -> Bool {
        guard key == shortcut.key.keyCode, flags.contains(shortcut.modifier.flag) else { return false }
        let others = Shortcut.Modifier.allCases.filter { $0 != shortcut.modifier }
        return !others.contains { flags.contains($0.flag) }
    }

    private static func characters(of event: CGEvent) -> String {
        var length = 0
        var chars = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: chars.count, actualStringLength: &length, unicodeString: &chars)
        return String(utf16CodeUnits: chars, count: length)
    }

    private func keyWhileOpen(_ key: Int, shift: Bool, text: String) {
        guard isOpen else { return }
        let shortcutKey: Int? = if case .keyboard(_, let k) = source { k } else { nil }

        switch key {
        case kVK_Tab, shortcutKey: move(shift ? -1 : 1); return
        case kVK_RightArrow: move(1); return
        case kVK_LeftArrow: move(-1); return
        case kVK_DownArrow: moveVertically(1); return
        case kVK_UpArrow: moveVertically(-1); return
        case kVK_Return: commit(); return
        case kVK_Escape:
            if searching && !query.isEmpty { setQuery("") } else { cancel() }
            return
        default: break
        }

        if searching {
            if key == kVK_Delete {
                setQuery(String(query.dropLast()))
            } else if let scalar = text.unicodeScalars.first, !CharacterSet.controlCharacters.contains(scalar) {
                setQuery(query + text)
            }
            return
        }

        switch key {
        case kVK_Space: commit()
        case kVK_ANSI_W: perform(.close)
        case kVK_ANSI_M: perform(.minimize)
        case kVK_ANSI_F: perform(.fullScreen)
        case kVK_ANSI_H: perform(.hideApp)
        case kVK_ANSI_Q: perform(.quitApp)
        case kVK_ANSI_Slash, kVK_ANSI_S: if Settings.shared.search { startSearch() }
        default: break
        }
    }

    // MARK: Trackpad

    /// A swipe step: opens the switcher, or moves the selection.
    func swipe(_ direction: Int) {
        if !isOpen {
            isOpen = true
            held = true
            source = .gesture
            open(Settings.shared.enabledShortcuts.first ?? Shortcut(), reverse: direction < 0)
        } else if case .gesture = source {
            move(direction)
        }
    }

    /// The fingers left the trackpad.
    func swipeEnded() {
        guard isOpen, held, case .gesture = source else { return }
        held = false
        released()
    }

    // MARK: Session

    private func open(_ shortcut: Shortcut, reverse: Bool) {
        guard isOpen else { return }
        allEntries = Self.filter(Self.visibleEntries(WindowRegistry.shared.snapshot()), by: shortcut)
        // Handoff items go first: the panel pins them in their own section on the left.
        if Settings.shared.handoff && shortcut.apps == .all {
            allEntries = HandoffItem.current().enumerated().map { WindowEntry(handoff: $1, index: $0) } + allEntries
        }
        entries = allEntries
        searching = false
        query = ""
        // ⌘Tab starts on the previous window (the 2nd window, after the pinned Handoff items); ⌘⇧Tab on the last one.
        let pinned = entries.prefix { $0.handoff != nil }.count
        let windows = entries.count - pinned
        selected = windows > 1 ? (reverse ? entries.count - 1 : pinned + 1) : (windows == 1 ? pinned : 0)
        ui.dockBadges = Settings.shared.appBadges ? DockBadges.current() : [:]

        // Start capturing previews now, so they are ready when the panel shows.
        ThumbnailStore.shared.refresh(Set(entries.map(\.id)), maxPixels: ui.thumbnailPixels) { [weak self] id, image in
            self?.ui.setThumbnail(id, image)
            self?.preview.setImage(image, for: id)
        }
        let work = DispatchWorkItem { [weak self] in self?.present() }
        pendingShow = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Settings.shared.showDelay, execute: work)
    }

    private func present() {
        pendingShow?.cancel()
        pendingShow = nil
        guard isOpen else { return }
        ui.show(entries, selected: selected, search: searching ? query : nil)
        updatePreview()
    }

    /// The modifier key went up (or the fingers left the trackpad).
    private func released() {
        guard isOpen else { return }
        if allEntries.isEmpty { cancel(); return }
        if searching || Settings.shared.keepOpen {
            if !ui.isVisible { present() }
            watchClicksOutside()
        } else {
            commit()
        }
    }

    private func startSearch() {
        searching = true
        watchClicksOutside()
        setQuery("")
    }

    private func setQuery(_ newQuery: String) {
        query = newQuery
        let words = query.lowercased().split(separator: " ").map(String.init)
        entries = words.isEmpty ? allEntries : allEntries.filter { entry in
            let haystack = "\(entry.appName) \(entry.title)".folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            return words.allSatisfy { haystack.contains($0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)) }
        }
        selected = entries.firstIndex { $0.handoff == nil } ?? 0 // Prefer a window over a pinned Handoff item.
        present()
    }

    private func move(_ delta: Int) {
        guard !entries.isEmpty else { return }
        setSelection((selected + delta + entries.count) % entries.count)
    }

    /// ↑/↓: one row up or down in the grid. Before the panel shows, the same as ←/→.
    private func moveVertically(_ direction: Int) {
        guard ui.isVisible else { move(direction); return }
        if let index = ui.tile(from: selected, vertical: direction) { setSelection(index) }
    }

    private func setSelection(_ index: Int) {
        guard entries.indices.contains(index), index != selected || !ui.isVisible else { return }
        selected = index
        ui.select(index)
        updatePreview()
    }

    private func updatePreview() {
        if Settings.shared.fullPreview, ui.isVisible, entries.indices.contains(selected) {
            preview.show(entries[selected], below: ui.windowNumber)
        } else {
            preview.hide()
        }
    }

    private func perform(_ action: Action) {
        guard entries.indices.contains(selected) else { return }
        let entry = entries[selected]
        if entry.handoff != nil { return } // Only "open" works on a Handoff item.
        switch action {
        case .close:
            entry.close()
            removeEntries { $0.id == entry.id }
        case .minimize:
            entry.minimize()
            updateEntries(where: { $0.id == entry.id }) { $0.isMinimized = true }
        case .hideApp:
            entry.hideApp()
            updateEntries(where: { $0.pid == entry.pid }) { $0.isHidden = true }
        case .quitApp:
            entry.quitApp()
            removeEntries { $0.pid == entry.pid }
        case .fullScreen:
            commit()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { entry.toggleFullScreen() }
            return
        }
        if allEntries.isEmpty { cancel(); return }
        selected = min(selected, max(entries.count - 1, 0))
        present()
    }

    private func removeEntries(where predicate: (WindowEntry) -> Bool) {
        allEntries.removeAll(where: predicate)
        entries.removeAll(where: predicate)
    }

    private func updateEntries(where predicate: (WindowEntry) -> Bool, _ change: (inout WindowEntry) -> Void) {
        for i in allEntries.indices where predicate(allEntries[i]) { change(&allEntries[i]) }
        for i in entries.indices where predicate(entries[i]) { change(&entries[i]) }
    }

    func commit() {
        guard isOpen else { return }
        let target = entries.indices.contains(selected) ? entries[selected] : nil
        close()
        target?.focus()
    }

    func cancel() {
        guard isOpen else { return }
        close()
    }

    private func close() {
        isOpen = false
        held = false
        searching = false
        pendingShow?.cancel()
        pendingShow = nil
        if let monitor = clickOutsideMonitor { NSEvent.removeMonitor(monitor) }
        clickOutsideMonitor = nil
        ui.hide()
        preview.hide()
        allEntries = []
        entries = []
    }

    /// While the switcher stays open, a click on any other app cancels it.
    private func watchClicksOutside() {
        guard clickOutsideMonitor == nil else { return }
        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.cancel()
        }
    }

    // MARK: Filters

    /// Applies the Windows settings: minimized, hidden and excluded apps.
    static func visibleEntries(_ all: [WindowEntry]) -> [WindowEntry] {
        let settings = Settings.shared
        let excluded = Set(settings.excludedApps)
        return all.filter { entry in
            if !settings.showMinimized && entry.isMinimized { return false }
            if !settings.showHidden && entry.isHidden { return false }
            if let id = entry.bundleID, excluded.contains(id) { return false }
            return true
        }
    }

    /// Applies the filters of one shortcut: apps, Spaces, screens.
    static func filter(_ entries: [WindowEntry], by shortcut: Shortcut) -> [WindowEntry] {
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let mouseScreen = NSScreen.withMouse.flatMap { NSScreen.screens.firstIndex(of: $0) }
        return entries.filter { entry in
            if shortcut.apps == .activeApp && entry.pid != frontPID { return false }
            if shortcut.spaces == .current && !entry.isOnCurrentSpace { return false }
            if shortcut.screens == .current && entry.screenIndex != mouseScreen { return false }
            return true
        }
    }
}
