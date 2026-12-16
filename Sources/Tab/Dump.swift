import AppKit

/// Debug mode: writes what Tab sees to a folder, then exits.
enum Dump {
    static func run(directory: URL) -> Never {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var log = "trusted=\(AXIsProcessTrusted()) screenRecording=\(CGPreflightScreenCaptureAccess()) skyLight=\(SkyLight.isAvailable)\n"

        let started = Date()
        WindowRegistry.shared.start()
        log += "start: \(Int(Date().timeIntervalSince(started) * 1000)) ms\n"

        // Let background scans finish.
        RunLoop.main.run(until: Date().addingTimeInterval(4))

        log += "dock badges: \(DockBadges.current())\n"
        log += "handoff: " + HandoffItem.current().map { "\($0.appName) from \($0.device)" }.joined(separator: ", ") + "\n"
        log += "dock items:\n" + DockBadges.describeItems().joined(separator: "\n") + "\n"
        let entries = WindowRegistry.shared.snapshot()
        log += "windows: \(entries.count)\n"
        for (i, e) in entries.enumerated() {
            let flags = [e.isOnScreen ? "onscreen" : "offscreen", e.badge(showLocation: true)]
                .filter { !$0.isEmpty }.joined(separator: ",")
            log += "\(i)\t\(e.id)\t\(e.appName)\t\(e.displayTitle)\t[\(flags)]\n"
        }

        // Try previews for every window, also off-screen ones, to see what ScreenCaptureKit gives.
        ThumbnailStore.shared.refresh(Set(entries.map(\.id)), maxPixels: 400, includeOffscreen: true) { id, image in
            guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { return }
            try? png.write(to: directory.appendingPathComponent("\(id).png"))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(4))

        try? log.write(to: directory.appendingPathComponent("windows.txt"), atomically: true, encoding: .utf8)
        exit(0)
    }
}
