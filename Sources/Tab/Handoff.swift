import AppKit
import ApplicationServices

/// An app or web page open on another device (iPhone, iPad…), offered by Handoff.
/// There is no public API for these, so Tab reads them from the Dock's Handoff icon.
struct HandoffItem {
    let element: AXUIElement
    let appName: String
    let device: String
    let icon: NSImage

    /// Opens it on this Mac (same as a click on the Dock's Handoff icon).
    func open() {
        AXUIElementPerformAction(element, kAXPressAction as CFString)
    }

    static func current() -> [HandoffItem] {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return [] }
        let axDock = AXUIElementCreateApplication(dock.processIdentifier)
        var items: [HandoffItem] = []
        for list in (AX.value(axDock, kAXChildrenAttribute) as [AXUIElement]?) ?? [] {
            for item in (AX.value(list, kAXChildrenAttribute) as [AXUIElement]?) ?? []
            where (AX.value(item, kAXSubroleAttribute) as String?) == "AXHandoffDockItem" {
                let name: String = AX.value(item, kAXTitleAttribute) ?? "App"
                let device = deviceName(AX.value(item, "AXStatusLabel") ?? "")
                items.append(HandoffItem(element: item, appName: name, device: device, icon: icon(appName: name, device: device)))
            }
        }
        return items
    }

    /// "com.apple.iphone-16-e-1" → "iPhone".
    private static func deviceName(_ model: String) -> String {
        let model = model.lowercased()
        if model.contains("iphone") { return "iPhone" }
        if model.contains("ipad") { return "iPad" }
        if model.contains("watch") { return "Apple Watch" }
        if model.contains("vision") { return "Apple Vision Pro" }
        if model.contains("mac") { return "Mac" }
        return "another device"
    }

    private static let appFolders = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                                     NSHomeDirectory() + "/Applications"]

    /// The local app's icon (if this Mac has the app), with a small device symbol, like the native switcher.
    private static func icon(appName: String, device: String) -> NSImage {
        let appPath = appFolders.map { "\($0)/\(appName).app" }.first { FileManager.default.fileExists(atPath: $0) }
        let base = appPath.map { NSWorkspace.shared.icon(forFile: $0) }
        let symbolName = device == "iPad" ? "ipad" : device == "Mac" ? "laptopcomputer" : "iphone"
        let size = NSSize(width: 256, height: 256)
        return NSImage(size: size, flipped: false) { rect in
            if let base {
                base.draw(in: rect)
            } else if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 160, weight: .regular)) {
                symbol.draw(in: rect.insetBy(dx: 48, dy: 32))
            }
            // Device symbol in a white circle, bottom-right.
            let circle = NSRect(x: rect.maxX - 104, y: 4, width: 100, height: 100)
            NSColor.white.setFill()
            NSBezierPath(ovalIn: circle).fill()
            if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 56, weight: .semibold)) {
                let tinted = NSImage(size: symbol.size, flipped: false) { r in
                    symbol.draw(in: r)
                    NSColor.black.set()
                    r.fill(using: .sourceAtop)
                    return true
                }
                let s = tinted.size
                tinted.draw(in: NSRect(x: circle.midX - s.width / 2, y: circle.midY - s.height / 2, width: s.width, height: s.height))
            }
            return true
        }
    }
}
