import AppKit
import ApplicationServices

/// Reads the red badges ("2", "•") that apps show on their Dock icons, from the Dock's accessibility tree.
enum DockBadges {
    /// Bundle id → badge text. Empty when the Dock cannot be read.
    static func current() -> [String: String] {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return [:] }
        let axDock = AXUIElementCreateApplication(dock.processIdentifier)
        let children: [AXUIElement] = AX.value(axDock, kAXChildrenAttribute) ?? []
        var badges: [String: String] = [:]
        for list in children where (AX.value(list, kAXRoleAttribute) as String?) == kAXListRole {
            let items: [AXUIElement] = AX.value(list, kAXChildrenAttribute) ?? []
            for item in items {
                guard let label: String = AX.value(item, "AXStatusLabel"), !label.isEmpty,
                      let url: URL = AX.value(item, kAXURLAttribute),
                      let bundleID = Bundle(url: url)?.bundleIdentifier else { continue }
                badges[bundleID] = label
            }
        }
        return badges
    }
}
