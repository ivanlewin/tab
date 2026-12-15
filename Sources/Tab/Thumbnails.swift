import AppKit
import ScreenCaptureKit

/// Captures window previews with ScreenCaptureKit and keeps the last image of each window.
/// Minimized and hidden windows cannot be captured, so they keep their last known image.
final class ThumbnailStore {
    static let shared = ThumbnailStore()
    private(set) var cache: [CGWindowID: NSImage] = [:]

    var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Captures the given windows. `update` is called on the main thread once per new image.
    func refresh(_ ids: Set<CGWindowID>, maxPixels: CGFloat, includeOffscreen: Bool = false,
                 update: @escaping (CGWindowID, NSImage) -> Void = { _, _ in }) {
        guard hasPermission, !ids.isEmpty else { return }
        Task.detached(priority: .userInitiated) {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            else { return }
            let windows = content.windows.filter { ids.contains($0.windowID) && (includeOffscreen || $0.isOnScreen) }

            await withTaskGroup(of: (CGWindowID, CGImage?).self) { group in
                for window in windows {
                    group.addTask {
                        let filter = SCContentFilter(desktopIndependentWindow: window)
                        let pixelScale = CGFloat(filter.pointPixelScale)
                        let size = window.frame.size
                        let fit = min(1, maxPixels / (max(size.width, size.height) * pixelScale))
                        let config = SCStreamConfiguration()
                        config.width = max(1, Int(size.width * pixelScale * fit))
                        config.height = max(1, Int(size.height * pixelScale * fit))
                        config.showsCursor = false
                        config.ignoreShadowsSingleWindow = true
                        let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                        return (window.windowID, image)
                    }
                }
                for await (id, cgImage) in group {
                    guard let cgImage else { continue }
                    let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                    await MainActor.run {
                        self.cache[id] = image
                        update(id, image)
                    }
                }
            }
        }
    }

    /// Captures one window at a large size, without caching. `done` runs on the main thread.
    func captureOne(_ id: CGWindowID, maxPixels: CGFloat, done: @escaping (NSImage) -> Void) {
        guard hasPermission else { return }
        Task.detached(priority: .userInitiated) {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
                  let window = content.windows.first(where: { $0.windowID == id }) else { return }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let pixelScale = CGFloat(filter.pointPixelScale)
            let size = window.frame.size
            let fit = min(1, maxPixels / (max(size.width, size.height) * pixelScale))
            let config = SCStreamConfiguration()
            config.width = max(1, Int(size.width * pixelScale * fit))
            config.height = max(1, Int(size.height * pixelScale * fit))
            config.showsCursor = false
            config.ignoreShadowsSingleWindow = true
            guard let cgImage = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else { return }
            let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            await MainActor.run { done(image) }
        }
    }
}
