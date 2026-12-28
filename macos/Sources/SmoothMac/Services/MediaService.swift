import AppKit
import SmoothCore

@MainActor
final class MediaService: ObservableObject {
    @Published var nowPlaying: NowPlayingInfo? = nil

    private var timer: Timer?

    init() {
        poll()
        let t = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.poll()
            }
        }
        t.tolerance = 1.0
        timer = t
    }

    deinit {
        timer?.invalidate()
    }

    func poll() {
        let runningIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let hasSpotify = runningIDs.contains("com.spotify.client")
        let hasMusic = runningIDs.contains("com.apple.Music")

        guard hasSpotify || hasMusic else {
            if nowPlaying != nil { nowPlaying = nil }
            return
        }

        Task.detached(priority: .utility) {
            let info: NowPlayingInfo?
            if hasSpotify, let sp = Self.querySpotify() {
                info = sp
            } else if hasMusic, let am = Self.queryAppleMusic() {
                info = am
            } else {
                info = nil
            }
            await MainActor.run { [weak self] in
                if self?.nowPlaying != info {
                    self?.nowPlaying = info
                }
            }
        }
    }

    func playPause() {
        sendCommand("playpause")
    }

    func nextTrack() {
        sendCommand("next track")
    }

    func previousTrack() {
        sendCommand("previous track")
    }

    private func sendCommand(_ cmd: String) {
        let appName = nowPlaying?.appName ?? "Spotify"
        Task.detached(priority: .userInitiated) {
            let src = """
            tell application "\(appName)"
                if it is running then \(cmd)
            end tell
            """
            var err: NSDictionary?
            NSAppleScript(source: src)?.executeAndReturnError(&err)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.poll()
        }
    }

    nonisolated private static func querySpotify() -> NowPlayingInfo? {
        let src = """
        tell application "Spotify"
            if player state is stopped then return ""
            set st to (player state as string)
            set tr to name of current track
            set ar to artist of current track
            set pos to player position
            set dur to (duration of current track) / 1000
            return st & "|||" & tr & "|||" & ar & "|||" & pos & "|||" & dur
        end tell
        """
        return parseResult(run(src), appName: "Spotify")
    }

    nonisolated private static func queryAppleMusic() -> NowPlayingInfo? {
        let src = """
        tell application "Music"
            if player state is stopped then return ""
            set st to (player state as string)
            set tr to name of current track
            set ar to artist of current track
            set pos to player position
            set dur to duration of current track
            return st & "|||" & tr & "|||" & ar & "|||" & pos & "|||" & dur
        end tell
        """
        return parseResult(run(src), appName: "Music")
    }

    nonisolated private static func run(_ source: String) -> String? {
        var err: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return nil }
        return script.executeAndReturnError(&err).stringValue
    }

    nonisolated private static func parseResult(_ raw: String?, appName: String) -> NowPlayingInfo? {
        guard let raw, !raw.isEmpty else { return nil }
        let parts = raw.components(separatedBy: "|||")
        guard parts.count >= 5 else { return nil }
        let state = parts[0].lowercased()
        let title = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let artist = parts[2].trimmingCharacters(in: .whitespacesAndNewlines)
        let pos = Double(parts[3].replacingOccurrences(of: ",", with: ".")) ?? 0
        let dur = Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0
        return NowPlayingInfo(
            appName: appName,
            title: title,
            artist: artist,
            isPlaying: state == "playing",
            positionSeconds: pos,
            durationSeconds: dur
        )
    }
}
