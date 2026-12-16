import AppKit
import ServiceManagement
import SwiftUI

final class SettingsWindow {
    static let shared = SettingsWindow()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            window.title = "Tab Settings"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralTab().tabItem { Label("General", systemImage: "gearshape") }
            ShortcutsTab().tabItem { Label("Shortcuts", systemImage: "keyboard") }
            AppearanceTab().tabItem { Label("Appearance", systemImage: "paintbrush") }
            WindowsTab().tabItem { Label("Windows", systemImage: "macwindow.on.rectangle") }
            ExtrasTab().tabItem { Label("Extras", systemImage: "puzzlepiece") }
        }
        .frame(width: 600, height: 480)
    }
}

// MARK: General

private struct GeneralTab: View {
    @ObservedObject private var settings = Settings.shared
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var accessibility = AXIsProcessTrusted()
    @State private var screenRecording = CGPreflightScreenCaptureAccess()

    var body: some View {
        Form {
            Section("Behaviour") {
                Toggle("Open at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { _, on in
                        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    }
                Toggle("Search (press / or S while the switcher is open)", isOn: $settings.search)
                Toggle("Keep the switcher open when I release the modifier key", isOn: $settings.keepOpen)
                LabeledContent("Delay before the switcher shows") {
                    HStack {
                        Slider(value: $settings.showDelay, in: 0...0.5, step: 0.05)
                        Text("\(Int(settings.showDelay * 1000)) ms").monospacedDigit().frame(width: 60, alignment: .trailing)
                    }
                }
            }
            Section("Permissions") {
                permissionRow("Accessibility (required)", granted: accessibility, pane: "Privacy_Accessibility")
                permissionRow("Screen Recording (previews)", granted: screenRecording, pane: "Privacy_ScreenCapture")
            }
        }
        .formStyle(.grouped)
        .onAppear {
            accessibility = AXIsProcessTrusted()
            screenRecording = CGPreflightScreenCaptureAccess()
        }
    }

    private func permissionRow(_ title: String, granted: Bool, pane: String) -> some View {
        LabeledContent(title) {
            if granted {
                Label("Granted", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Open System Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
                }
            }
        }
    }
}

// MARK: Shortcuts

private struct ShortcutsTab: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        Form {
            Section {
                ForEach($settings.shortcuts) { $shortcut in
                    ShortcutRow(shortcut: $shortcut) {
                        settings.shortcuts.removeAll { $0.id == shortcut.id }
                    }
                }
                Button("Add Shortcut") { settings.shortcuts.append(Shortcut(modifier: .option, key: .tab)) }
                    .disabled(settings.shortcuts.count >= Settings.maxShortcuts)
            } header: {
                Text("Shortcuts (up to \(Settings.maxShortcuts))")
            } footer: {
                Text("Hold the modifier and press the key to open. Add ⇧ to go backwards. Release the modifier to switch. While Tab runs, it turns off macOS shortcuts that use the same keys, such as the ⌘Tab app switcher.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct ShortcutRow: View {
    @Binding var shortcut: Shortcut
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("", isOn: $shortcut.isEnabled).labelsHidden()
                Picker("", selection: $shortcut.modifier) {
                    ForEach(Shortcut.Modifier.allCases, id: \.self) { Text($0.symbol).tag($0) }
                }.labelsHidden().frame(width: 60)
                Text("+")
                Picker("", selection: $shortcut.key) {
                    ForEach(Shortcut.Key.allCases, id: \.self) { Text($0.symbol).tag($0) }
                }.labelsHidden().frame(width: 90)
                Spacer()
                Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
            }
            HStack {
                Picker("Apps", selection: $shortcut.apps) {
                    Text("All apps").tag(Shortcut.AppFilter.all)
                    Text("Active app").tag(Shortcut.AppFilter.activeApp)
                }
                Picker("Spaces", selection: $shortcut.spaces) {
                    Text("All").tag(Shortcut.SpaceFilter.all)
                    Text("Current").tag(Shortcut.SpaceFilter.current)
                }
                Picker("Screens", selection: $shortcut.screens) {
                    Text("All").tag(Shortcut.ScreenFilter.all)
                    Text("Current").tag(Shortcut.ScreenFilter.current)
                }
            }
            .font(.caption)
        }
        .padding(.vertical, 4)
        .opacity(shortcut.isEnabled ? 1 : 0.5)
    }
}

// MARK: Appearance

private struct AppearanceTab: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        Form {
            Section("Style") {
                Picker("Style", selection: $settings.style) {
                    ForEach(Style.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Size") {
                    HStack {
                        Slider(value: $settings.tileScale, in: 0.6...1.6, step: 0.1)
                        Text("\(Int(settings.tileScale * 100))%").monospacedDigit().frame(width: 50, alignment: .trailing)
                    }
                }
                Text("Tiles shrink automatically when there are too many windows for the screen.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Details") {
                Toggle("Show app badges (the red dot or number from the Dock)", isOn: $settings.appBadges)
                Toggle("Show a badge with the Space or screen of each window", isOn: $settings.spaceBadges)
                Toggle("Show close, minimize and full-screen buttons on hover", isOn: $settings.hoverButtons)
                Toggle("Show a full-size preview of the selected window", isOn: $settings.fullPreview)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: Windows

private struct WindowsTab: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        Form {
            Section("Show") {
                Toggle("Minimized windows", isOn: $settings.showMinimized)
                Toggle("Windows of hidden apps", isOn: $settings.showHidden)
                Toggle("Handoff: apps and Safari pages open on your iPhone or iPad", isOn: $settings.handoff)
            }
            Section {
                if settings.excludedApps.isEmpty {
                    Text("No excluded apps.").foregroundStyle(.secondary)
                }
                ForEach(settings.excludedApps, id: \.self) { bundleID in
                    HStack {
                        Image(nsImage: AppInfo.icon(bundleID)).resizable().frame(width: 18, height: 18)
                        Text(AppInfo.name(bundleID))
                        Text(bundleID).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button { settings.excludedApps.removeAll { $0 == bundleID } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                HStack {
                    Menu("Add Running App") {
                        ForEach(AppInfo.runningApps(excluding: settings.excludedApps), id: \.self) { bundleID in
                            Button(AppInfo.name(bundleID)) { settings.excludedApps.append(bundleID) }
                        }
                    }
                    Button("Add App…") { addAppFromFinder() }
                }
            } header: {
                Text("Excluded apps")
            } footer: {
                Text("Windows of these apps never show in the switcher. Useful for virtual machines and remote desktops.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func addAppFromFinder() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, !settings.excludedApps.contains(id) {
                settings.excludedApps.append(id)
            }
        }
    }
}

enum AppInfo {
    static func name(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    static func icon(_ bundleID: String) -> NSImage {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    static func runningApps(excluding: [String]) -> [String] {
        let ids = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap(\.bundleIdentifier)
            .filter { !excluding.contains($0) && $0 != Bundle.main.bundleIdentifier }
        return Array(Set(ids)).sorted { name($0).localizedCaseInsensitiveCompare(name($1)) == .orderedAscending }
    }
}

// MARK: Extras

private struct ExtrasTab: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        Form {
            Section {
                Toggle("Swipe on the trackpad to switch windows", isOn: $settings.trackpadSwipe)
                Picker("Fingers", selection: $settings.trackpadFingers) {
                    Text("3 fingers").tag(3)
                    Text("4 fingers").tag(4)
                }
                .disabled(!settings.trackpadSwipe)
            } header: {
                Text("Trackpad")
            } footer: {
                Text("Swipe left or right to open the switcher and move. Lift your fingers to switch. If macOS uses the same swipe (System Settings → Trackpad → More Gestures), both will act: change one of them.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Allow the command-line tool", isOn: $settings.commandLine)
                Text(verbatim: "\(Bundle.main.executablePath ?? "/Applications/Tab.app/Contents/MacOS/Tab") list\n\(Bundle.main.executablePath ?? "Tab") focus <window-id>")
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            } header: {
                Text("Command line")
            } footer: {
                Text("Lists and focuses windows from the terminal or scripts. Tab must be running.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
