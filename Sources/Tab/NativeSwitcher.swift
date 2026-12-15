import Foundation

/// Turns the macOS app switcher (system "symbolic hotkeys" 1 = ⌘Tab, 2 = ⌘⇧Tab) off while Tab runs,
/// so Tab gets ⌘Tab. An event tap alone cannot stop it: the system handles these keys first.
/// The change is in memory only (no settings file). Tab turns it on again when it quits; a logout also resets it.
enum NativeSwitcher {
    private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private typealias SetEnabledFn = @convention(c) (Int32, Bool) -> Int32
    private static let setEnabledFn: SetEnabledFn? = dlsym(handle, "CGSSetSymbolicHotKeyEnabled")
        .map { unsafeBitCast($0, to: SetEnabledFn.self) }

    private static let hotKeys: [Int32] = [1, 2] // ⌘Tab, ⌘⇧Tab

    static func setEnabled(_ enabled: Bool) {
        guard let setEnabledFn else { return }
        for id in hotKeys { _ = setEnabledFn(id, enabled) }
    }

    /// Turns the macOS switcher on again if Tab quits or gets a termination signal.
    static func restoreOnExit() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                setEnabled(true)
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private static var signalSources: [DispatchSourceSignal] = []
}
