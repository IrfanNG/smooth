import AppKit
import SmoothCore

@MainActor
final class UpdateService: ObservableObject {
    @Published var availableRelease: SmoothReleaseInfo? = nil
    @Published var lastChecked: Date? = nil
    @Published var isChecking: Bool = false

    nonisolated static let currentVersion = "0.6.0-mac3"
    nonisolated private static let latestAPI = "https://api.github.com/repos/IrfanNG/smooth/releases/latest"

    private var enabled: Bool
    private var timer: Timer?

    init(enabled: Bool) {
        self.enabled = enabled
        if enabled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 40.0) { [weak self] in
                self?.checkNow()
            }
            timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.checkNow()
                }
            }
        }
    }

    deinit {
        timer?.invalidate()
    }

    func updateEnabled(_ enabled: Bool) {
        self.enabled = enabled
        if !enabled {
            availableRelease = nil
        }
    }

    func checkNow() {
        guard !isChecking else { return }
        isChecking = true
        let current = Self.currentVersion

        Task.detached(priority: .utility) {
            var found: SmoothReleaseInfo? = nil
            if let url = URL(string: Self.latestAPI) {
                var req = URLRequest(url: url)
                req.setValue("Smooth-macOS/\(current)", forHTTPHeaderField: "User-Agent")
                req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse,
                   http.statusCode == 200,
                   let text = String(data: data, encoding: .utf8) {
                    found = SmoothReleaseParser.parseLatestRelease(text, currentVersion: current)
                }
            }

            let release = found
            await MainActor.run { [weak self] in
                self?.isChecking = false
                self?.lastChecked = Date()
                if let release {
                    self?.availableRelease = release
                }
            }
        }
    }

    func openDownload() {
        guard let rel = availableRelease else { return }
        let target = rel.downloadURL ?? rel.htmlURL
        if let url = URL(string: target) {
            NSWorkspace.shared.open(url)
        }
    }
}
