import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = SwitcherController()
    private let tap = HotkeyTap()
    private var statusItem: NSStatusItem!
    private var retryTimer: Timer?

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

        // The tap fails until Accessibility is granted. Retry until it works.
        if !tap.start() {
            retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
                if self?.tap.start() == true { timer.invalidate() }
            }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let hint = NSMenuItem(title: tap.isRunning ? "Hold ⌥ and press Tab to switch" : "Waiting for Accessibility permission…", action: nil, keyEquivalent: "")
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
        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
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

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            NSLog("Tab: open at login failed: \(error)")
        }
    }
}

// `Tab --list` prints the window list and exits (debug aid; needs Accessibility for the terminal).
if CommandLine.arguments.contains("--list") {
    for entry in WindowList.current() {
        let flags = (entry.isMinimized ? " [minimized]" : "") + (entry.isHidden ? " [hidden]" : "")
        print("\(entry.id)\t\(entry.appName)\t\(entry.displayTitle)\(flags)")
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
