import AppKit
import ApplicationServices

// Private APIs. Most macOS window switchers (AltTab included) use these, because
// the public APIs cannot see windows on other Spaces or focus one exact window.

/// Maps an AX window to its CGWindowID.
@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Makes an AXUIElement from a raw token (pid + element id). Used to find windows on other Spaces.
@_silgen_name("_AXUIElementCreateWithRemoteToken")
func _AXUIElementCreateWithRemoteToken(_ token: CFData) -> Unmanaged<AXUIElement>?

struct PSN {
    var high: UInt32 = 0
    var low: UInt32 = 0
}

@_silgen_name("GetProcessForPID")
func _GetProcessForPID(_ pid: pid_t, _ psn: UnsafeMutablePointer<PSN>) -> OSStatus

enum SkyLight {
    private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)

    private typealias SetFrontFn = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32) -> Int32
    private typealias PostEventFn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt8>) -> Int32

    private static let setFront: SetFrontFn? = dlsym(handle, "_SLPSSetFrontProcessWithOptions")
        .map { unsafeBitCast($0, to: SetFrontFn.self) }
    private static let postEvent: PostEventFn? = dlsym(handle, "SLPSPostEventRecordTo")
        .map { unsafeBitCast($0, to: PostEventFn.self) }

    static var isAvailable: Bool { setFront != nil && postEvent != nil }

    /// Brings one exact window to the front, switching to its Space if needed.
    /// Returns false if the private API is not available.
    static func focus(pid: pid_t, windowID: CGWindowID) -> Bool {
        guard let setFront, let postEvent else { return false }
        var psn = PSN()
        guard _GetProcessForPID(pid, &psn) == noErr else { return false }
        let userGenerated: UInt32 = 0x200
        _ = withUnsafeMutableBytes(of: &psn) { setFront($0.baseAddress!, windowID, userGenerated) }

        // Make it the key window: two synthetic event records (same bytes as AltTab / Hammerspoon).
        for kind: UInt8 in [0x01, 0x02] {
            var bytes = [UInt8](repeating: 0, count: 0xF8)
            bytes[0x04] = 0xF8
            bytes[0x08] = kind
            bytes[0x3A] = 0x10
            withUnsafeBytes(of: windowID) { raw in
                for (i, b) in raw.enumerated() { bytes[0x3C + i] = b }
            }
            for i in 0x20..<0x30 { bytes[i] = 0xFF }
            _ = withUnsafeMutableBytes(of: &psn) { psnPtr in
                bytes.withUnsafeMutableBufferPointer { postEvent(psnPtr.baseAddress!, $0.baseAddress!) }
            }
        }
        return true
    }
}
