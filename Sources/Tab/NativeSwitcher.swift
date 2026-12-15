import Foundation

/// Turns off macOS system shortcuts ("symbolic hotkeys") that use the same keys as a Tab shortcut,
/// for example the ⌘Tab app switcher. An event tap alone cannot stop them: the system handles them first.
/// The change is in memory only (no settings file). Tab turns them on again when it quits; a logout also resets them.
enum NativeSwitcher {
    private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private typealias GetFn = @convention(c) (Int32, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt32>) -> Int32
    private typealias IsEnabledFn = @convention(c) (Int32) -> Bool
    private typealias SetEnabledFn = @convention(c) (Int32, Bool) -> Int32
    private static let getFn: GetFn? = dlsym(handle, "CGSGetSymbolicHotKeyValue").map { unsafeBitCast($0, to: GetFn.self) }
    private static let isEnabledFn: IsEnabledFn? = dlsym(handle, "CGSIsSymbolicHotKeyEnabled").map { unsafeBitCast($0, to: IsEnabledFn.self) }
    private static let setEnabledFn: SetEnabledFn? = dlsym(handle, "CGSSetSymbolicHotKeyEnabled").map { unsafeBitCast($0, to: SetEnabledFn.self) }

    /// System shortcuts that Tab turned off (to turn on again later).
    private static var disabledByTab: Set<Int32> = []
    private static let modifierBits: UInt32 = 0x1C0000 // ⌘ ⌥ ⌃ (⇧ is ignored: ⇧ means "backwards")

    /// Turns off every system shortcut that conflicts with an enabled Tab shortcut,
    /// and turns on again the ones that no longer conflict.
    static func update(for shortcuts: [Shortcut]) {
        guard let getFn, let isEnabledFn, let setEnabledFn else { return }
        restoreAll()
        for id: Int32 in 0..<256 {
            var character: UInt16 = 0, keyCode: UInt16 = 0, modifiers: UInt32 = 0
            guard getFn(id, &character, &keyCode, &modifiers) == 0 else { continue }
            let conflicts = shortcuts.contains {
                Int(keyCode) == $0.key.keyCode && (modifiers & modifierBits) == $0.modifier.systemMask
            }
            if conflicts && isEnabledFn(id) {
                _ = setEnabledFn(id, false)
                disabledByTab.insert(id)
            }
        }
    }

    static func restoreAll() {
        guard let setEnabledFn else { return }
        for id in disabledByTab { _ = setEnabledFn(id, true) }
        disabledByTab = []
    }

    /// Turns the system shortcuts on again if Tab gets a termination signal.
    static func restoreOnExit() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                restoreAll()
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private static var signalSources: [DispatchSourceSignal] = []
}
