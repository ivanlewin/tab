import AppKit

/// `Tab list` and `Tab focus <id>` from the terminal. The command talks to the running Tab
/// through a local Mach message port, so it needs no permissions of its own.
enum CommandLineTool {
    static let portName = "local.tab.Tab.cli" as CFString
    static let usage = """
    Usage:
      Tab list              List windows (most recent first): id, app, title, badge
      Tab focus <id>        Bring the window with this id to the front
    """

    // MARK: Client (runs in the terminal process)

    /// Returns nil if the arguments are not a command.
    static func runIfCommand(_ arguments: [String]) -> Int32? {
        guard let command = arguments.dropFirst().first, ["list", "focus", "help", "--help"].contains(command) else { return nil }
        if command == "help" || command == "--help" { print(usage); return 0 }
        guard let port = CFMessagePortCreateRemote(nil, portName) else {
            FileHandle.standardError.write("Tab is not running, or the command-line tool is off in Settings → Extras.\n".data(using: .utf8)!)
            return 1
        }
        let request = arguments.dropFirst().joined(separator: " ").data(using: .utf8)! as CFData
        var reply: Unmanaged<CFData>?
        let status = CFMessagePortSendRequest(port, 0, request, 2, 5, CFRunLoopMode.defaultMode.rawValue, &reply)
        guard status == kCFMessagePortSuccess, let data = reply?.takeRetainedValue() as Data?,
              let text = String(data: data, encoding: .utf8) else {
            FileHandle.standardError.write("No answer from Tab (error \(status)).\n".data(using: .utf8)!)
            return 1
        }
        if text.hasPrefix("error:") {
            FileHandle.standardError.write((text + "\n").data(using: .utf8)!)
            return 1
        }
        if !text.isEmpty { print(text) }
        return 0
    }

    // MARK: Server (runs in the app)

    private static var port: CFMessagePort?
    private static var source: CFRunLoopSource?

    static func setServerEnabled(_ enabled: Bool) {
        if enabled, port == nil {
            var shouldFree: DarwinBoolean = false
            port = CFMessagePortCreateLocal(nil, portName, { _, _, data, _ in
                let request = data.flatMap { String(data: $0 as Data, encoding: .utf8) } ?? ""
                let reply = CommandLineTool.answer(request)
                return Unmanaged.passRetained(reply.data(using: .utf8)! as CFData)
            }, nil, &shouldFree)
            if let port {
                source = CFMessagePortCreateRunLoopSource(nil, port, 0)
                CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            }
        } else if !enabled, let current = port {
            if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
            CFMessagePortInvalidate(current)
            port = nil
            source = nil
        }
    }

    private static func answer(_ request: String) -> String {
        let parts = request.split(separator: " ").map(String.init)
        switch parts.first {
        case "list":
            return WindowRegistry.shared.snapshot().map { entry in
                [String(entry.id), entry.appName, entry.title, entry.badge(showLocation: true)].joined(separator: "\t")
            }.joined(separator: "\n")
        case "focus":
            guard parts.count == 2, let id = CGWindowID(parts[1]) else { return "error: focus needs a window id (see `Tab list`)" }
            guard let entry = WindowRegistry.shared.snapshot().first(where: { $0.id == id }) else { return "error: no window with id \(id)" }
            entry.focus()
            return ""
        default:
            return "error: unknown command\n" + usage
        }
    }
}
