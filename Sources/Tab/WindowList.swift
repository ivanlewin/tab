import AppKit
import ApplicationServices

/// Private but stable API (used by most window switchers): maps an AX window to its CGWindowID.
@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// One window that the switcher can show.
struct WindowEntry {
    let id: CGWindowID
    let app: NSRunningApplication
    let element: AXUIElement
    let title: String
    var isMinimized: Bool
    var isHidden: Bool

    var pid: pid_t { app.processIdentifier }
    var appName: String { app.localizedName ?? "?" }
    var displayTitle: String { title.isEmpty ? appName : title }
}

enum WindowList {
    static func ax<T>(_ element: AXUIElement, _ attribute: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? T
    }

    /// Windows on the current Space (plus minimized and hidden ones), most recent first.
    static func current() -> [WindowEntry] {
        let ownPID = ProcessInfo.processInfo.processIdentifier

        // Front-to-back order of on-screen windows. This is a good approximation of "most recently used".
        var zOrder: [CGWindowID: Int] = [:]
        if let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for (index, window) in info.enumerated() {
                if let id = window[kCGWindowNumber as String] as? CGWindowID { zOrder[id] = index }
            }
        }

        var entries: [WindowEntry] = []
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && app.processIdentifier != ownPID {
            let axApp = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(axApp, 0.25) // A frozen app must not freeze the switcher.
            guard let windows: [AXUIElement] = ax(axApp, kAXWindowsAttribute) else { continue }
            for window in windows {
                var id: CGWindowID = 0
                guard _AXUIElementGetWindow(window, &id) == .success, id != 0 else { continue }
                let subrole: String? = ax(window, kAXSubroleAttribute)
                guard subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole else { continue }
                entries.append(WindowEntry(
                    id: id,
                    app: app,
                    element: window,
                    title: ax(window, kAXTitleAttribute) ?? "",
                    isMinimized: ax(window, kAXMinimizedAttribute) ?? false,
                    isHidden: app.isHidden
                ))
            }
        }

        // On-screen windows by z-order, then hidden/minimized windows at the end.
        return entries.enumerated().sorted { a, b in
            let za = zOrder[a.element.id] ?? Int.max, zb = zOrder[b.element.id] ?? Int.max
            return za != zb ? za < zb : a.offset < b.offset
        }.map(\.element)
    }
}

extension WindowEntry {
    func focus() {
        if isHidden { app.unhide() }
        if isMinimized {
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        let axApp = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(axApp, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        app.activate()
    }

    func close() {
        if let button: AXUIElement = WindowList.ax(element, kAXCloseButtonAttribute) {
            AXUIElementPerformAction(button, kAXPressAction as CFString)
        }
    }

    func minimize() {
        AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    }

    func quitApp() { app.terminate() }
    func hideApp() { app.hide() }
}
