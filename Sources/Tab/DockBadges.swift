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

    /// Debug: one line per Dock item (role, subrole, title, URL, badge).
    static func describeItems() -> [String] {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return [] }
        let axDock = AXUIElementCreateApplication(dock.processIdentifier)
        var lines: [String] = []
        for list in (AX.value(axDock, kAXChildrenAttribute) as [AXUIElement]?) ?? [] {
            for item in (AX.value(list, kAXChildrenAttribute) as [AXUIElement]?) ?? [] {
                let role: String = AX.value(item, kAXRoleAttribute) ?? "?"
                let subrole: String = AX.value(item, kAXSubroleAttribute) ?? "?"
                let title: String = AX.value(item, kAXTitleAttribute) ?? ""
                let url: URL? = AX.value(item, kAXURLAttribute)
                let label: String = AX.value(item, "AXStatusLabel") ?? ""
                var names: CFArray?
                AXUIElementCopyAttributeNames(item, &names)
                let attributes = (names as? [String])?.joined(separator: ",") ?? ""
                lines.append("\(role)\t\(subrole)\t\(title)\t\(url?.absoluteString ?? "")\t\(label)\t[\(attributes)]")
            }
        }
        return lines
    }
}
