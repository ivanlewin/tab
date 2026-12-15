import AppKit
import ApplicationServices

/// Keeps a live list of all windows of all apps, on every Space, in most-recently-used order.
///
/// - The AX "windows" attribute only returns windows on the current Space. To find the
///   others, each app is scanned once by AX element id ("brute force", as AltTab does).
/// - AX observers then report new, focused and closed windows, so no rescans are needed.
/// - All state is on the main thread. Only the brute-force scan runs in the background.
final class WindowRegistry {
    static let shared = WindowRegistry()

    private struct Tracked {
        let element: AXUIElement
        let app: NSRunningApplication
    }

    private var windows: [CGWindowID: Tracked] = [:]
    private var mru: [CGWindowID] = [] // Most recent first.
    private var observers: [pid_t: AXObserver] = [:]
    private var lastScan: [pid_t: Date] = [:]
    private let scanQueue = DispatchQueue(label: "tab.scan", qos: .utility)
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    /// Called after the user goes to another Space (to refresh previews).
    var onSpaceChange: (() -> Void)?

    // MARK: Start

    func start() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25) // A frozen app must not freeze Tab.

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.track(app, attempt: 0)
        }
        center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.untrack(app.processIdentifier)
        }
        center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.noteFocusedWindow(of: app)
        }
        center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.registerVisibleWindows()
            self?.onSpaceChange?()
        }

        for app in NSWorkspace.shared.runningApplications { track(app, attempt: 0) }

        // First order: the current screen z-order. It becomes real MRU as the user switches.
        mru = Self.cgWindows(onScreenOnly: true).map(\.id).filter { windows[$0] != nil }
        if let front = NSWorkspace.shared.frontmostApplication { noteFocusedWindow(of: front) }
    }

    // MARK: Snapshot for the switcher

    func snapshot() -> [WindowEntry] {
        let cg = Self.cgWindows(onScreenOnly: false)
        let cgByID = Dictionary(cg.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        // Drop windows that no longer exist.
        for id in windows.keys where cgByID[id] == nil { remove(id) }

        // Self-heal: a normal-size window we do not know means a missed scan. Rescan that app (rate-limited).
        let unknownPIDs = Set(cg.filter { windows[$0.id] == nil && $0.isNormalSize }.map(\.pid))
        for pid in unknownPIDs where observers[pid] != nil {
            if let app = NSRunningApplication(processIdentifier: pid) { bruteForce(app, minInterval: 30) }
        }

        let ordered = (mru + windows.keys.filter { !mru.contains($0) }.sorted()).filter { cgByID[$0] != nil }
        let layout = Spaces.layout()
        let spaceOf = Spaces.spaces(of: ordered)
        return ordered.compactMap { id in
            guard let tracked = windows[id], let info = cgByID[id] else { return nil }
            let space = spaceOf[id]
            return WindowEntry(
                id: id,
                app: tracked.app,
                element: tracked.element,
                title: AX.value(tracked.element, kAXTitleAttribute) ?? "",
                isMinimized: AX.value(tracked.element, kAXMinimizedAttribute) ?? false,
                isHidden: tracked.app.isHidden,
                isFullScreen: AX.value(tracked.element, "AXFullScreen") ?? false,
                isOnScreen: info.isOnScreen,
                frame: info.frame,
                spaceID: space,
                spaceLabel: space.flatMap { layout.labels[$0] },
                isOnCurrentSpace: space.map { layout.current.contains($0) } ?? info.isOnScreen,
                screenIndex: NSScreen.containing(cgRect: info.frame)?.index
            )
        }
    }

    func moveToFront(_ id: CGWindowID) {
        guard windows[id] != nil else { return }
        mru.removeAll { $0 == id }
        mru.insert(id, at: 0)
    }

    // MARK: Apps

    private func track(_ app: NSRunningApplication, attempt: Int) {
        let pid = app.processIdentifier
        guard app.activationPolicy == .regular, pid != ownPID, observers[pid] == nil, !app.isTerminated else { return }

        let axApp = AXUIElementCreateApplication(pid)
        var created: AXObserver?
        guard AXObserverCreate(pid, axCallback, &created) == .success, let observer = created else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let results = [kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification].map {
            AXObserverAddNotification(observer, axApp, $0 as CFString, refcon)
        }
        // A just-launched app may not answer yet. Try again a few times.
        if results.contains(where: { $0 != .success && $0 != .notificationAlreadyRegistered }) {
            if attempt < 5 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.track(app, attempt: attempt + 1) }
            }
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        observers[pid] = observer

        let visible: [AXUIElement] = AX.value(axApp, kAXWindowsAttribute) ?? []
        visible.forEach { register($0, app: app) }
        bruteForce(app, minInterval: 0)
    }

    private func untrack(_ pid: pid_t) {
        if let observer = observers.removeValue(forKey: pid) {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        lastScan[pid] = nil
        for (id, tracked) in windows where tracked.app.processIdentifier == pid { remove(id) }
    }

    private func noteFocusedWindow(of app: NSRunningApplication) {
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        if let window: AXUIElement = AX.value(axApp, kAXFocusedWindowAttribute),
           let id = register(window, app: app) {
            moveToFront(id)
        }
    }

    private func registerVisibleWindows() {
        for pid in observers.keys {
            guard let app = NSRunningApplication(processIdentifier: pid) else { continue }
            let windows: [AXUIElement] = AX.value(AXUIElementCreateApplication(pid), kAXWindowsAttribute) ?? []
            windows.forEach { register($0, app: app) }
        }
    }

    // MARK: Windows

    @discardableResult
    private func register(_ element: AXUIElement, app: NSRunningApplication) -> CGWindowID? {
        guard let id = AX.windowID(element) else { return nil }
        if windows[id] != nil { return id }
        guard AX.isRealWindow(element) else { return nil }
        windows[id] = Tracked(element: element, app: app)
        if let observer = observers[app.processIdentifier] {
            AXObserverAddNotification(observer, element, kAXUIElementDestroyedNotification as CFString,
                                      Unmanaged.passUnretained(self).toOpaque())
        }
        return id
    }

    private func remove(_ id: CGWindowID) {
        windows[id] = nil
        mru.removeAll { $0 == id }
    }

    fileprivate func handle(_ element: AXUIElement, _ notification: String) {
        switch notification {
        case kAXUIElementDestroyedNotification:
            if let id = windows.first(where: { CFEqual($0.value.element, element) })?.key { remove(id) }
        case kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification:
            var pid: pid_t = 0
            guard AXUIElementGetPid(element, &pid) == .success,
                  let app = NSRunningApplication(processIdentifier: pid),
                  let id = register(element, app: app) else { return }
            if notification == kAXFocusedWindowChangedNotification || mru.isEmpty || app.isActive {
                moveToFront(id)
            }
        default:
            break
        }
    }

    /// Finds windows on all Spaces by asking for AX elements by raw id.
    private func bruteForce(_ app: NSRunningApplication, minInterval: TimeInterval) {
        let pid = app.processIdentifier
        if let last = lastScan[pid], Date().timeIntervalSince(last) < minInterval { return }
        lastScan[pid] = Date()

        scanQueue.async { [weak self] in
            let found = Self.scanWindowElements(pid: pid)
            DispatchQueue.main.async {
                guard let self, self.observers[pid] != nil else { return }
                found.forEach { self.register($0, app: app) }
            }
        }
    }

    static func scanWindowElements(pid: pid_t) -> [AXUIElement] {
        var token = Data(count: 20)
        token.replaceSubrange(0..<4, with: withUnsafeBytes(of: pid) { Data($0) })
        token.replaceSubrange(8..<12, with: withUnsafeBytes(of: Int32(0x636F_636F)) { Data($0) }) // "coco"

        var found: [AXUIElement] = []
        var timeouts = 0
        for elementID: UInt64 in 0..<1000 {
            token.replaceSubrange(12..<20, with: withUnsafeBytes(of: elementID) { Data($0) })
            guard let element = _AXUIElementCreateWithRemoteToken(token as CFData)?.takeRetainedValue() else { continue }
            var subrole: CFTypeRef?
            let error = AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
            if error == .cannotComplete {
                timeouts += 1
                if timeouts > 3 { break } // The app does not answer. Stop.
                continue
            }
            if let s = subrole as? String, s == kAXStandardWindowSubrole || s == kAXDialogSubrole {
                found.append(element)
            }
        }
        return found
    }

    // MARK: CoreGraphics window list

    struct CGWindow {
        let id: CGWindowID
        let pid: pid_t
        let isOnScreen: Bool
        let frame: CGRect
        var isNormalSize: Bool { frame.width >= 200 && frame.height >= 150 }
    }

    /// Layer-0 (normal) windows. With `onScreenOnly`, in front-to-back order.
    static func cgWindows(onScreenOnly: Bool) -> [CGWindow] {
        let options: CGWindowListOption = onScreenOnly ? [.optionOnScreenOnly, .excludeDesktopElements] : [.optionAll, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap { info in
            guard let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  (info[kCGWindowLayer as String] as? Int) == 0 else { return nil }
            let bounds = (info[kCGWindowBounds as String] as? NSDictionary)
                .flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) } ?? .zero
            return CGWindow(
                id: id,
                pid: pid,
                isOnScreen: info[kCGWindowIsOnscreen as String] as? Bool ?? false,
                frame: bounds
            )
        }
    }
}

private func axCallback(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString, _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    Unmanaged<WindowRegistry>.fromOpaque(refcon).takeUnretainedValue().handle(element, notification as String)
}
