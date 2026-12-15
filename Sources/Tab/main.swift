import AppKit
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = SwitcherController()
    private let tap = HotkeyTap()
    private var statusItem: NSStatusItem!
    private var retryTimer: Timer?
    private var subscriptions: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "Tab")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        tap.handler = { [unowned self] type, event in controller.handle(type, event) }

        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        AXIsProcessTrustedWithOptions(prompt)
        if !ThumbnailStore.shared.hasPermission { CGRequestScreenCaptureAccess() }

        // The tap and the window registry need Accessibility. Retry until it is granted.
        if !startServices() {
            retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
                if self?.startServices() == true { timer.invalidate() }
            }
        }
    }

    private var registryStarted = false

    private func startServices() -> Bool {
        guard AXIsProcessTrusted(), tap.start() else { return false }
        if !registryStarted {
            registryStarted = true
            NativeSwitcher.restoreOnExit()
            Settings.shared.$shortcuts
                .sink { shortcuts in NativeSwitcher.update(for: shortcuts.filter(\.isEnabled)) }
                .store(in: &subscriptions)
            Settings.shared.$commandLine
                .sink { CommandLineTool.setServerEnabled($0) }
                .store(in: &subscriptions)
            Trackpad.shared.controller = controller
            Settings.shared.$trackpadSwipe.combineLatest(Settings.shared.$trackpadFingers)
                .sink { enabled, fingers in Trackpad.shared.setEnabled(enabled, fingers: fingers) }
                .store(in: &subscriptions)
            WindowRegistry.shared.onSpaceChange = { Self.capturePreviewsSoon() }
            WindowRegistry.shared.start()
            Self.capturePreviewsSoon()
        }
        return true
    }

    /// Previews can only be captured for windows on the current Space, so capture them each time the user gets there.
    static func capturePreviewsSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            let ids = WindowRegistry.shared.snapshot().filter(\.isOnScreen).map(\.id)
            ThumbnailStore.shared.refresh(Set(ids), maxPixels: 480)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        NativeSwitcher.restoreAll()
    }

    private var shortcutHint: String {
        let labels = Settings.shared.enabledShortcuts.map(\.label)
        return labels.isEmpty ? "No shortcut on (see Settings)" : "Shortcuts: " + labels.joined(separator: ", ")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let hint = NSMenuItem(title: tap.isRunning ? shortcutHint : "Waiting for Accessibility permission…", action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)
        menu.addItem(.separator())

        let accessibility = NSMenuItem(title: "Accessibility permission", action: #selector(openAccessibility), keyEquivalent: "")
        accessibility.state = AXIsProcessTrusted() ? .on : .off
        menu.addItem(accessibility)
        let screen = NSMenuItem(title: "Screen Recording permission (previews)", action: #selector(openScreenRecording), keyEquivalent: "")
        screen.state = ThumbnailStore.shared.hasPermission ? .on : .off
        menu.addItem(screen)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Tab", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) { item.target = self }
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func openScreenRecording() {
        CGRequestScreenCaptureAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    @objc private func openSettings() {
        SettingsWindow.shared.show()
    }
}

// `Tab list`, `Tab focus <id>`: command-line client. Talks to the running app, then exits.
if let status = CommandLineTool.runIfCommand(CommandLine.arguments) {
    exit(status)
}

// `Tab --dump DIR`: start the registry, wait, then write the window list and previews to DIR and exit.
// Debug aid. Run it with `open -n /Applications/Tab.app --args --dump /tmp/tab-dump` so it gets Tab's permissions.
if let i = CommandLine.arguments.firstIndex(of: "--dump"), i + 1 < CommandLine.arguments.count {
    Dump.run(directory: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
