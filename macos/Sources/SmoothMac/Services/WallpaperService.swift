import AppKit
import SmoothCore

@MainActor
final class WallpaperService: ObservableObject {
    @Published var extractedAccent: SmoothColor? = nil
    @Published var wallpaperImage: NSImage? = nil

    private var workspaceObserver: NSObjectProtocol?

    init() {
        refresh()
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    deinit {
        if let obs = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
    }

    func refresh() {
        guard let screen = NSScreen.main,
              let url = NSWorkspace.shared.desktopImageURL(for: screen)
        else { return }

        Task.detached(priority: .utility) {
            let accent = Self.extractAccent(from: url)
            await MainActor.run { [weak self] in
                if let accent {
                    self?.extractedAccent = accent
                }
            }
        }
    }

    nonisolated private static func extractAccent(from url: URL) -> SmoothColor? {
        guard let image = NSImage(contentsOf: url) else { return nil }
        let width = 64
        let height = 64
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let ctx = CGContext(
            data: &rgba,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }

        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return SmoothColor.extractAccent(rgba: rgba)
    }
}
