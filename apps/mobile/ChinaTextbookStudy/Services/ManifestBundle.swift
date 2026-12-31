import Foundation

/// A bundle may reuse an immutable asset from an older release in this repo.
struct ManifestBundle: Codable, Hashable {
    let name: String
    let bytes: Int64
    let sha256: String
    var releaseTag: String? = nil

    enum CodingKeys: String, CodingKey {
        case name, bytes, sha256
        case releaseTag = "release_tag"
    }

    func downloadURL(relativeTo base: URL) throws -> URL {
        func safe(_ component: String) -> Bool {
            component.range(of: "^[A-Za-z0-9][A-Za-z0-9._-]*$", options: .regularExpression) != nil
        }
        guard safe(name), releaseTag.map(safe) ?? true else {
            throw URLError(.badURL)
        }
        let location = releaseTag.map { base.deletingLastPathComponent().appendingPathComponent($0) } ?? base
        return location.appendingPathComponent(name)
    }
}

/// Only mirror immutable releases published and verified on both origins.
/// Relative paths, other publishers and unmirrored tags stay on their original route.
enum ReleaseDownloadRoutes {
    static let mirrorHost = "d3nmsqi4n72idj.cloudfront.net"
    static let mirroredTag = "v1.9.7-ios-resources"
    private static let verifiedTags: Set<String> = [mirroredTag, "v1.9.6-ios-resources", "v1.9.5-ios-resources"]

    static func requests(for url: URL) -> [URLRequest] {
        var direct = URLRequest(url: url)
        let name = url.lastPathComponent
        let tag = url.deletingLastPathComponent().lastPathComponent
        guard verifiedTags.contains(tag),
              name == "ios-manifest.json" || name.range(of: #"^(data|audio-ios)-[A-Za-z0-9_-]+\.zip$"#, options: .regularExpression) != nil,
              url.absoluteString == "https://github.com/wuwangzhang1216/congcong-school/releases/download/\(tag)/\(name)",
              let mirror = URL(string: "https://\(mirrorHost)/ios/\(tag)/\(name)")
        else { return [direct] }
        var primary = URLRequest(url: mirror)
        // Limit inactivity on the first route, not total download time.
        direct.timeoutInterval = 60
        primary.timeoutInterval = 15
        return [primary, direct]
    }
}
