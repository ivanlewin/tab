import Foundation

/// Swipe left/right with 3 (or 4) fingers to open the switcher and move; lift the fingers to switch.
/// Uses the private MultitouchSupport framework (raw finger positions from the trackpad).
final class Trackpad {
    static let shared = Trackpad()

    private typealias ContactCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
    private typealias CreateListFn = @convention(c) () -> Unmanaged<CFArray>?
    private typealias RegisterFn = @convention(c) (UnsafeMutableRawPointer, ContactCallback) -> Void
    private typealias StartFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
    private typealias StopFn = @convention(c) (UnsafeMutableRawPointer) -> Int32

    private let handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY)
    private lazy var createList: CreateListFn? = dlsym(handle, "MTDeviceCreateList").map { unsafeBitCast($0, to: CreateListFn.self) }
    private lazy var register: RegisterFn? = dlsym(handle, "MTRegisterContactFrameCallback").map { unsafeBitCast($0, to: RegisterFn.self) }
    private lazy var unregister: RegisterFn? = dlsym(handle, "MTUnregisterContactFrameCallback").map { unsafeBitCast($0, to: RegisterFn.self) }
    private lazy var start: StartFn? = dlsym(handle, "MTDeviceStart").map { unsafeBitCast($0, to: StartFn.self) }
    private lazy var stop: StopFn? = dlsym(handle, "MTDeviceStop").map { unsafeBitCast($0, to: StopFn.self) }

    private var devices: CFArray?
    weak var controller: SwitcherController?

    // Gesture state. Only touched on the callback thread (guarded by the lock to be safe).
    private let lock = NSLock()
    private var fingers = 3
    private var tracking = false
    private var startX: Float = 0
    private var startY: Float = 0
    private var steps = 0
    private let stepWidth: Float = 0.12 // Part of the trackpad width per step.

    private static let touchSize = 96   // sizeof(MTTouch)
    private static let positionOffset = 32 // MTTouch.normalized.position

    func setEnabled(_ enabled: Bool, fingers: Int) {
        lock.lock(); self.fingers = fingers; lock.unlock()
        if enabled { startListening() } else { stopListening() }
    }

    private func startListening() {
        guard devices == nil, let createList, let register, let start,
              let list = createList()?.takeRetainedValue() else { return }
        devices = list
        for i in 0..<CFArrayGetCount(list) {
            guard let device = UnsafeMutableRawPointer(mutating: CFArrayGetValueAtIndex(list, i)) else { continue }
            register(device, Trackpad.callback)
            _ = start(device, 0)
        }
    }

    private func stopListening() {
        guard let list = devices, let unregister, let stop else { return }
        for i in 0..<CFArrayGetCount(list) {
            guard let device = UnsafeMutableRawPointer(mutating: CFArrayGetValueAtIndex(list, i)) else { continue }
            unregister(device, Trackpad.callback)
            _ = stop(device)
        }
        devices = nil
    }

    private static let callback: ContactCallback = { _, touches, count, _, _ in
        Trackpad.shared.frame(touches, count: Int(count))
        return 0
    }

    private func frame(_ touches: UnsafeMutableRawPointer?, count: Int) {
        lock.lock()
        defer { lock.unlock() }

        guard count == fingers, let touches else {
            // Fingers lifted (or a different number of fingers): the gesture ends.
            if tracking {
                tracking = false
                if steps != 0 { DispatchQueue.main.async { self.controller?.swipeEnded() } }
            }
            return
        }

        var x: Float = 0, y: Float = 0
        for i in 0..<count {
            let base = touches + i * Self.touchSize + Self.positionOffset
            x += base.load(as: Float.self)
            y += (base + 4).load(as: Float.self)
        }
        x /= Float(count); y /= Float(count)

        if !tracking {
            tracking = true
            startX = x; startY = y
            steps = 0
            return
        }
        let dx = x - startX, dy = y - startY
        if steps == 0 && abs(dy) > abs(dx) { return } // Vertical swipe: not ours.
        let target = Int(dx / stepWidth)
        while steps != target {
            let direction = target > steps ? 1 : -1
            steps += direction
            DispatchQueue.main.async { self.controller?.swipe(direction) }
        }
    }
}
