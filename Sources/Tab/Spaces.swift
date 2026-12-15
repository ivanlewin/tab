import AppKit

/// Space (virtual desktop) information from private CoreGraphics/SkyLight calls.
enum Spaces {
    private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private typealias ConnectionFn = @convention(c) () -> Int32
    private typealias SpacesForWindowsFn = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias DisplaySpacesFn = @convention(c) (Int32) -> Unmanaged<CFArray>?

    private static let connectionFn: ConnectionFn? = dlsym(handle, "CGSMainConnectionID").map { unsafeBitCast($0, to: ConnectionFn.self) }
    private static let spacesForWindowsFn: SpacesForWindowsFn? = dlsym(handle, "CGSCopySpacesForWindows").map { unsafeBitCast($0, to: SpacesForWindowsFn.self) }
    private static let displaySpacesFn: DisplaySpacesFn? = dlsym(handle, "CGSCopyManagedDisplaySpaces").map { unsafeBitCast($0, to: DisplaySpacesFn.self) }

    struct Layout {
        /// Space id → "Space N", N = position in the Mission Control Spaces bar (all displays, left to right).
        var labels: [UInt64: String] = [:]
        /// The visible Space of each display.
        var current: Set<UInt64> = []
    }

    static func layout() -> Layout {
        var layout = Layout()
        guard let connectionFn, let displaySpacesFn,
              let displays = displaySpacesFn(connectionFn())?.takeRetainedValue() as? [[String: Any]] else { return layout }
        var number = 0
        for display in displays {
            if let current = display["Current Space"] as? [String: Any], let id = spaceID(current) {
                layout.current.insert(id)
            }
            for space in display["Spaces"] as? [[String: Any]] ?? [] {
                guard let id = spaceID(space) else { continue }
                number += 1
                layout.labels[id] = "Space \(number)"
            }
        }
        return layout
    }

    /// The Space of each window (first one, if a window is on all Spaces).
    static func spaces(of windowIDs: [CGWindowID]) -> [CGWindowID: UInt64] {
        guard let connectionFn, let spacesForWindowsFn else { return [:] }
        let connection = connectionFn()
        let allSpaces: Int32 = 0x7
        var result: [CGWindowID: UInt64] = [:]
        for id in windowIDs {
            let ids = [NSNumber(value: id)] as CFArray
            if let spaces = spacesForWindowsFn(connection, allSpaces, ids)?.takeRetainedValue() as? [NSNumber],
               let first = spaces.first {
                result[id] = first.uint64Value
            }
        }
        return result
    }

    private static func spaceID(_ dict: [String: Any]) -> UInt64? {
        (dict["ManagedSpaceID"] as? NSNumber)?.uint64Value ?? (dict["id64"] as? NSNumber)?.uint64Value
    }
}

extension NSScreen {
    /// The screen that contains a rectangle in CoreGraphics coordinates (top-left origin), by its center.
    static func containing(cgRect rect: CGRect) -> (index: Int, screen: NSScreen)? {
        guard let primaryHeight = screens.first?.frame.height else { return nil }
        let center = NSPoint(x: rect.midX, y: primaryHeight - rect.midY)
        for (index, screen) in screens.enumerated() where NSMouseInRect(center, screen.frame, false) {
            return (index, screen)
        }
        return nil
    }

    static var withMouse: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? main
    }
}
