// SPDX-License-Identifier: MIT
import Foundation

/// Comprueba si hay una versión nueva publicada en GitHub Releases.
/// No envía ningún dato personal: solo hace una petición pública a la
/// API de GitHub. La descarga e instalación las hace `UpdateInstaller`.
public struct UpdateChecker {
    public struct Release: Sendable {
        public var version: String
        public var pageURL: URL
        public var dmgURL: URL?
        /// Archivo `.dmg.sha256` publicado junto al DMG.
        public var sha256URL: URL?
        public var notes: String
    }

    public let repository: String   // "propietario/repositorio"

    public init(repository: String) { self.repository = repository }

    public var isConfigured: Bool {
        let parts = repository.split(separator: "/")
        return parts.count == 2 && !repository.contains("OWNER")
    }

    public func latest() async throws -> Release? {
        guard isConfigured,
              let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String,
              let page = (obj["html_url"] as? String).flatMap(URL.init(string:)) else { return nil }
        let assets = (obj["assets"] as? [[String: Any]]) ?? []
        let urls = assets.compactMap { $0["browser_download_url"] as? String }
        let dmg = urls.first { $0.lowercased().hasSuffix(".dmg") }.flatMap(URL.init(string:))
        let sha = urls.first { $0.lowercased().hasSuffix(".dmg.sha256") }.flatMap(URL.init(string:))
        return Release(version: tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV")),
                       pageURL: page, dmgURL: dmg, sha256URL: sha, notes: (obj["body"] as? String) ?? "")
    }

    /// Compara versiones del tipo 1.2.3 (ignora sufijos como -beta).
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ v: String) -> [Int] {
            let core = v.split(separator: "-").first.map(String.init) ?? v
            return core.split(separator: ".").map { Int($0) ?? 0 }
        }
        let a = parts(candidate), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}
