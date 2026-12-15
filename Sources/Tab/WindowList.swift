import AppKit
import ApplicationServices

/// One window that the switcher can show (a snapshot; read fresh each time the switcher opens).
struct WindowEntry {
    let id: CGWindowID
    let app: NSRunningApplication
    let element: AXUIElement
    let title: String
    var isMinimized: Bool
    var isHidden: Bool
    var isFullScreen: Bool
    let isOnScreen: Bool
    /// CoreGraphics coordinates (top-left origin).
    let frame: CGRect
    let spaceID: UInt64?
    let spaceLabel: String?
    let isOnCurrentSpace: Bool
    let screenIndex: Int?

    var pid: pid_t { app.processIdentifier }
    var appName: String { app.localizedName ?? "?" }
    var displayTitle: String { title.isEmpty ? appName : title }
    var bundleID: String? { app.bundleIdentifier }

    /// Short status text for the tile badge, or "" for none.
    func badge(showLocation: Bool) -> String {
        var parts: [String] = []
        if isMinimized { parts.append("Minimized") }
        if isHidden { parts.append("Hidden") }
        if showLocation {
            if !isOnCurrentSpace, let spaceLabel { parts.append(spaceLabel) }
            if NSScreen.screens.count > 1, let screenIndex { parts.append("Screen \(screenIndex + 1)") }
        }
        return parts.joined(separator: " · ")
    }
}

enum AX {
    static func value<T>(_ element: AXUIElement, _ attribute: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? T
    }

    static func windowID(_ element: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        return _AXUIElementGetWindow(element, &id) == .success && id != 0 ? id : nil
    }

    static func isRealWindow(_ element: AXUIElement) -> Bool {
        let subrole: String? = value(element, kAXSubroleAttribute)
        return subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole
    }
}

extension WindowEntry {
    func focus() {
        if isHidden { app.unhide() }
        if isMinimized {
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        if !SkyLight.focus(pid: pid, windowID: id) {
            app.activate()
        }
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        WindowRegistry.shared.moveToFront(id)
    }

    func close() {
        if let button: AXUIElement = AX.value(element, kAXCloseButtonAttribute) {
            AXUIElementPerformAction(button, kAXPressAction as CFString)
        }
    }

    func minimize() {
        AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    }

    func toggleFullScreen() {
        AXUIElementSetAttributeValue(element, "AXFullScreen" as CFString, (!isFullScreen) as CFBoolean)
    }

    func quitApp() { app.terminate() }
    func hideApp() { app.hide() }
}
