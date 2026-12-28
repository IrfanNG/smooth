import Foundation

public struct SmoothReleaseInfo: Equatable, Sendable {
    public let version: String
    public let tagName: String
    public let notes: String
    public let htmlURL: String
    public let downloadURL: String?

    public init(version: String, tagName: String, notes: String, htmlURL: String, downloadURL: String?) {
        self.version = version
        self.tagName = tagName
        self.notes = notes
        self.htmlURL = htmlURL
        self.downloadURL = downloadURL
    }
}

/// Port of Smooth's `crates/core/src/release.rs` version comparison & GitHub Releases JSON parser.
public enum SmoothReleaseParser {
    public static func parseLatestRelease(_ json: String, currentVersion: String) -> SmoothReleaseInfo? {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        if (obj["draft"] as? Bool) == true || (obj["prerelease"] as? Bool) == true {
            return nil
        }

        guard let tag = obj["tag_name"] as? String, !tag.isEmpty else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard isNewer(candidate: version, current: currentVersion) else { return nil }

        let notes = (obj["body"] as? String) ?? ""
        let htmlURL = (obj["html_url"] as? String) ?? "https://github.com/IrfanNG/smooth/releases"
        let assets = (obj["assets"] as? [[String: Any]]) ?? []

        let macAsset = assets.first { a in
            let name = ((a["name"] as? String) ?? "").lowercased()
            return name.hasSuffix(".dmg") || (name.contains("macos") && name.hasSuffix(".zip"))
        }
        let downloadURL = macAsset?["browser_download_url"] as? String

        return SmoothReleaseInfo(
            version: version,
            tagName: tag,
            notes: notes,
            htmlURL: htmlURL,
            downloadURL: downloadURL
        )
    }

    /// Compares versions such as `0.6.0-mac3` vs `0.6.0-mac2` or `0.7.0` vs `0.6.0-mac3`.
    public static func isNewer(candidate: String, current: String) -> Bool {
        let a = versionTuple(candidate)
        let b = versionTuple(current)
        if a.major != b.major { return a.major > b.major }
        if a.minor != b.minor { return a.minor > b.minor }
        if a.patch != b.patch { return a.patch > b.patch }
        return a.macRev > b.macRev
    }

    private static func versionTuple(_ raw: String) -> (major: Int, minor: Int, patch: Int, macRev: Int) {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "v", with: "", options: [.anchored, .caseInsensitive])
        let mainAndSuffix = cleaned.split(separator: "-", maxSplits: 1)
        let nums = mainAndSuffix[0].split(separator: ".").compactMap { Int($0) }
        let major = nums.count > 0 ? nums[0] : 0
        let minor = nums.count > 1 ? nums[1] : 0
        let patch = nums.count > 2 ? nums[2] : 0

        let macRev: Int
        if mainAndSuffix.count == 2 {
            let digits = mainAndSuffix[1].filter(\.isNumber)
            macRev = Int(digits) ?? 0
        } else {
            macRev = 999
        }
        return (major, minor, patch, macRev)
    }
}
