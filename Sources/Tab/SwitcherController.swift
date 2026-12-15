import AppKit
import Carbon.HIToolbox

/// Hold ⌘, press Tab to open and cycle, release ⌘ to switch.
final class SwitcherController {
    private(set) var isOpen = false
    private var entries: [WindowEntry] = []
    private var selected = 0
    private let ui = SwitcherUI()
    private var pendingShow: DispatchWorkItem?

    /// Delay before the panel shows. A quick ⌘Tab switches without a flash.
    private let showDelay: TimeInterval = 0.1

    init() {
        ui.onHover = { [weak self] index in self?.setSelection(index) }
        ui.onClick = { [weak self] index in
            self?.setSelection(index)
            self?.commit()
        }
    }

    // MARK: Keyboard (called from the event tap; return true to swallow)

    func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let flags = event.flags
        let command = flags.contains(.maskCommand)
        let key = Int(event.getIntegerValueField(.keyboardEventKeycode))

        switch type {
        case .flagsChanged:
            if isOpen && !command { DispatchQueue.main.async { self.commit() } }
            return false
        case .keyDown:
            if !isOpen {
                let isTrigger = key == kVK_Tab && command && !flags.contains(.maskAlternate) && !flags.contains(.maskControl)
                guard isTrigger else { return false }
                isOpen = true
                let reverse = flags.contains(.maskShift)
                DispatchQueue.main.async { self.open(reverse: reverse) }
                return true
            }
            let shift = flags.contains(.maskShift)
            DispatchQueue.main.async { self.keyWhileOpen(key, shift: shift) }
            return true
        case .keyUp:
            return isOpen
        default:
            return false
        }
    }

    private func keyWhileOpen(_ key: Int, shift: Bool) {
        switch key {
        case kVK_Tab: move(shift ? -1 : 1)
        case kVK_RightArrow, kVK_DownArrow: move(1)
        case kVK_LeftArrow, kVK_UpArrow: move(-1)
        case kVK_Escape: cancel()
        case kVK_Return, kVK_Space: commit()
        case kVK_ANSI_W: actOnSelected { $0.close(); self.entries.remove(at: self.selected) }
        case kVK_ANSI_M: actOnSelected { $0.minimize(); self.entries[self.selected].isMinimized = true }
        case kVK_ANSI_H: actOnSelected { entry in
            entry.hideApp()
            for i in self.entries.indices where self.entries[i].pid == entry.pid { self.entries[i].isHidden = true }
        }
        case kVK_ANSI_Q: actOnSelected { entry in
            entry.quitApp()
            self.entries.removeAll { $0.pid == entry.pid }
        }
        default: break
        }
    }

    // MARK: State

    private func open(reverse: Bool) {
        entries = Self.visibleEntries(WindowRegistry.shared.snapshot())
        guard isOpen, !entries.isEmpty else { return }
        selected = entries.count > 1 ? (reverse ? entries.count - 1 : 1) : 0

        // Start capturing previews now, so they are ready when the panel shows.
        ThumbnailStore.shared.refresh(Set(entries.map(\.id)), maxPixels: ui.thumbnailPixels) { [weak self] id, image in
            self?.ui.setThumbnail(id, image)
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isOpen else { return }
            self.ui.show(self.entries, selected: self.selected)
        }
        pendingShow = work
        DispatchQueue.main.asyncAfter(deadline: .now() + showDelay, execute: work)
    }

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

    private func move(_ delta: Int) {
        guard !entries.isEmpty else { return }
        setSelection((selected + delta + entries.count) % entries.count)
    }

    private func setSelection(_ index: Int) {
        guard entries.indices.contains(index) else { return }
        selected = index
        ui.select(index)
    }

    /// Runs an action on the selected window, then redraws the panel with the changed list.
    private func actOnSelected(_ action: (WindowEntry) -> Void) {
        guard entries.indices.contains(selected) else { return }
        action(entries[selected])
        if entries.isEmpty { cancel(); return }
        selected = min(selected, entries.count - 1)
        pendingShow?.cancel()
        ui.show(entries, selected: selected)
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
        pendingShow?.cancel()
        pendingShow = nil
        ui.hide()
        entries = []
    }
}
