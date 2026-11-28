// SPDX-License-Identifier: MIT
import Foundation

public enum WindowsDownloadError: LocalizedError {
    case editionNotFound
    case languageNotAvailable(String)
    case blockedByMicrosoft(String)
    case noARM64Link
    case unexpectedResponse(String)

    public var errorDescription: String? {
        switch self {
        case .editionNotFound: return L10n.tr("error.msdl.edition")
        case let .languageNotAvailable(lang): return L10n.tr("error.msdl.language %@", lang)
        case let .blockedByMicrosoft(detail): return L10n.tr("error.msdl.blocked %@", detail)
        case .noARM64Link: return L10n.tr("error.msdl.noLink")
        case let .unexpectedResponse(detail): return L10n.tr("error.msdl.unexpected %@", detail)
        }
    }
}

/// Enlace temporal de descarga de la ISO oficial de Windows 11 ARM64.
public struct WindowsDownloadLink: Sendable {
    public var url: URL
    public var language: String
    public var fileName: String
    /// SHA-256 publicado por Microsoft en la página de descarga, si se encontró.
    public var expectedSHA256: String?
}

/// Obtiene el enlace oficial de descarga de la ISO de Windows 11 ARM64
/// desde los servidores de Microsoft, siguiendo el mismo procedimiento
/// que la página https://www.microsoft.com/software-download/windows11arm64
/// (y que la herramienta libre Fido): sesión, comprobación anti-abuso,
/// información del SKU por idioma y enlaces por SKU.
///
/// Microsoft puede bloquear temporalmente estas peticiones automáticas
/// (error 715-123130). En ese caso Umbral lo explica y ofrece abrir la
/// página oficial en Safari para descargar la ISO manualmente.
public final class WindowsDownloader: @unchecked Sendable {
    static let pageURL = URL(string: "https://www.microsoft.com/en-us/software-download/windows11arm64")!
    static let profile = "606624d44113"
    static let orgID = "y6jn8c31"
    static let instanceID = "560dc9f3-1aa5-4a2f-b63c-9e18f8d0e175"
    /// Identificadores conocidos de "Windows 11 (multi-edition ISO for Arm64)"
    /// por si la página cambia; primero se intentan los que aparezcan en ella.
    static let fallbackEditionIDs = ["3324", "3321"]
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private let session: URLSession
    private let sessionID = UUID().uuidString.lowercased()

    public init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpAdditionalHeaders = ["User-Agent": Self.userAgent, "Accept-Language": "en-US,en;q=0.9"]
        cfg.timeoutIntervalForRequest = 30
        session = URLSession(configuration: cfg)
    }

    private func get(_ url: URL, referer: String? = nil) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: url)
        if let referer { req.setValue(referer, forHTTPHeaderField: "Referer") }
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw WindowsDownloadError.unexpectedResponse("no HTTP") }
        return (data, http)
    }

    private func json(_ data: Data) throws -> [String: Any] {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw WindowsDownloadError.unexpectedResponse("JSON")
        }
        return obj
    }

    /// Ejecuta todo el procedimiento y devuelve el enlace (válido 24 horas).
    public func resolveLink(language: WindowsLanguage) async throws -> WindowsDownloadLink {
        // 1. Página oficial: identificadores de edición y sumas SHA-256
        let (pageData, _) = try await get(Self.pageURL)
        let page = String(decoding: pageData, as: UTF8.self)
        var editions = Self.parseEditionIDs(from: page)
        for id in Self.fallbackEditionIDs where !editions.contains(id) { editions.append(id) }
        let hashes = Self.parseHashes(from: page)

        // 2. Sesión y comprobación anti-abuso (igual que el navegador)
        _ = try? await get(URL(string: "https://vlscppe.microsoft.com/tags?org_id=\(Self.orgID)&session_id=\(sessionID)")!)
        let mdtURL = URL(string: "https://ov-df.microsoft.com/mdt.js?instanceId=\(Self.instanceID)&PageId=si&session_id=\(sessionID)")!
        if let mdt = try? await get(mdtURL) {
            let js = String(decoding: mdt.0, as: UTF8.self)
            if let w = Self.firstMatch(#"[?&]w=([A-F0-9]+)"#, in: js),
               let rticks = Self.firstMatch(#"rticks\=\"\+?(\d+)"#, in: js) {
                let ms = Int64(Date().timeIntervalSince1970 * 1000)
                let reply = "https://ov-df.microsoft.com/?session_id=\(sessionID)&CustomerId=\(Self.instanceID)&PageId=si&w=\(w)&mdt=\(ms)&rticks=\(rticks)"
                _ = try? await get(URL(string: reply)!)
            }
        }

        // 3. SKU del idioma
        var lastError: Error = WindowsDownloadError.editionNotFound
        for edition in editions {
            do {
                let skuURL = URL(string: "https://www.microsoft.com/software-download-connector/api/getskuinformationbyproductedition?profile=\(Self.profile)&productEditionId=\(edition)&SKU=undefined&friendlyFileName=undefined&Locale=en-US&sessionID=\(sessionID)")!
                let (skuData, _) = try await get(skuURL)
                let skuInfo = try json(skuData)
                if let errors = skuInfo["Errors"] as? [[String: Any]], let first = errors.first {
                    throw WindowsDownloadError.unexpectedResponse((first["Value"] as? String) ?? "?")
                }
                guard let skus = skuInfo["Skus"] as? [[String: Any]], !skus.isEmpty else {
                    throw WindowsDownloadError.editionNotFound
                }
                guard let sku = skus.first(where: { ($0["Language"] as? String) == language.microsoftSKUName }),
                      let skuID = sku["Id"] else {
                    throw WindowsDownloadError.languageNotAvailable(language.localizedName)
                }

                // 4. Enlaces del SKU
                let linksURL = URL(string: "https://www.microsoft.com/software-download-connector/api/GetProductDownloadLinksBySku?profile=\(Self.profile)&productEditionId=undefined&SKU=\(skuID)&friendlyFileName=undefined&Locale=en-US&sessionID=\(sessionID)")!
                let (linkData, _) = try await get(linksURL, referer: "https://www.microsoft.com/software-download/windows11")
                let links = try json(linkData)
                if let errors = links["Errors"] as? [[String: Any]], let first = errors.first {
                    let type = (first["Type"] as? Int) ?? 0
                    let value = (first["Value"] as? String) ?? "?"
                    if type == 9 {
                        throw WindowsDownloadError.blockedByMicrosoft("715-123130 (\(sessionID))")
                    }
                    throw WindowsDownloadError.unexpectedResponse(value)
                }
                guard let options = links["ProductDownloadOptions"] as? [[String: Any]] else {
                    throw WindowsDownloadError.noARM64Link
                }
                // DownloadType: 0 = x86, 1 = x64, 2 = ARM64
                let arm = options.first { ($0["DownloadType"] as? Int) == 2 }
                    ?? options.first { (($0["Uri"] as? String) ?? "").lowercased().contains("arm64") }
                guard let uriString = arm?["Uri"] as? String, let uri = URL(string: uriString),
                      uri.scheme == "https", let host = uri.host?.lowercased(),
                      host.hasSuffix("microsoft.com") || host.hasSuffix(".windowsupdate.com") || host.hasSuffix("akamaized.net") else {
                    throw WindowsDownloadError.noARM64Link
                }
                let fileName = uri.lastPathComponent.isEmpty ? "Win11_Arm64.iso" : uri.lastPathComponent
                return WindowsDownloadLink(url: uri, language: language.tag, fileName: fileName,
                                           expectedSHA256: Self.hash(for: language, in: hashes))
            } catch let e as WindowsDownloadError {
                if case .blockedByMicrosoft = e { throw e }
                if case .languageNotAvailable = e { throw e }
                lastError = e
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    // MARK: Análisis de la página (funciones puras, probadas)

    /// Valores de `<option value="NNNN">…Arm64…</option>`.
    public static func parseEditionIDs(from html: String) -> [String] {
        let pattern = #"<option[^>]*value="(\d{3,5})"[^>]*>([^<]*)</option>"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = html as NSString
        var ids: [String] = []
        for m in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let id = ns.substring(with: m.range(at: 1))
            let label = ns.substring(with: m.range(at: 2)).lowercased()
            if label.contains("arm64") || label.contains("arm 64"), !ids.contains(id) { ids.append(id) }
        }
        return ids
    }

    /// Tabla de sumas de la página: pares (idioma, SHA-256) en celdas de tabla.
    public static func parseHashes(from html: String) -> [String: String] {
        let pattern = #"<td[^>]*>\s*([A-Za-z][A-Za-z ()\-]+?)\s*(?:64-bit)?\s*</td>\s*<td[^>]*>\s*([A-Fa-f0-9]{64})\s*</td>"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [:] }
        let ns = html as NSString
        var result: [String: String] = [:]
        for m in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let lang = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
            result[lang.lowercased()] = ns.substring(with: m.range(at: 2)).lowercased()
        }
        return result
    }

    static func hash(for language: WindowsLanguage, in table: [String: String]) -> String? {
        let key = language.microsoftSKUName.lowercased()
        if let h = table[key] { return h }
        // Algunas páginas añaden "Arm64" u otras palabras al nombre.
        return table.first(where: { $0.key.hasPrefix(key + " ") || $0.key == key + " arm64" })?.value
    }

    static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }
}

/// Controladores virtio-win (proyecto Fedora, licencia BSD/GPL).
public enum VirtioDownloader {
    public static let url = URL(string: "https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/virtio-win.iso")!
    public static let fileName = "virtio-win.iso"
}
