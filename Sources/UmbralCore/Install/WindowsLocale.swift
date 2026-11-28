// SPDX-License-Identifier: MIT
import Foundation

/// Idiomas de Windows que Umbral sabe descargar y configurar.
public struct WindowsLanguage: Hashable, Sendable, Identifiable {
    /// Etiqueta BCP 47 usada por Windows Setup, p. ej. "es-ES".
    public let tag: String
    /// Nombre del idioma tal como lo devuelve el servicio de descargas de
    /// Microsoft (campo `Language` del SKU), p. ej. "Spanish".
    public let microsoftSKUName: String
    public var id: String { tag }

    public var localizedName: String { L10n.tr("language.\(tag)") }

    public static let all: [WindowsLanguage] = [
        WindowsLanguage(tag: "es-ES", microsoftSKUName: "Spanish"),
        WindowsLanguage(tag: "es-MX", microsoftSKUName: "Spanish (Mexico)"),
        WindowsLanguage(tag: "en-US", microsoftSKUName: "English (United States)"),
        WindowsLanguage(tag: "en-GB", microsoftSKUName: "English International")
    ]

    public static func forTag(_ tag: String) -> WindowsLanguage? {
        all.first { $0.tag.lowercased() == tag.lowercased() }
    }

    /// Idioma recomendado según el idioma del Mac.
    public static func recommended(for locale: Locale = .current) -> WindowsLanguage {
        let id = locale.identifier.replacingOccurrences(of: "_", with: "-")
        if let exact = forTag(id) { return exact }
        let lang = id.split(separator: "-").first.map(String.init) ?? "es"
        if lang == "en" { return all[2] }
        if id.hasSuffix("MX") || id.hasSuffix("419") { return all[1] }
        return all[0]
    }
}

/// Correspondencia entre zonas horarias de macOS (IANA) y de Windows.
public enum TimeZoneMapper {
    static let table: [String: String] = [
        "Europe/Madrid": "Romance Standard Time",
        "Europe/Paris": "Romance Standard Time",
        "Europe/Brussels": "Romance Standard Time",
        "Europe/Berlin": "W. Europe Standard Time",
        "Europe/Rome": "W. Europe Standard Time",
        "Europe/Amsterdam": "W. Europe Standard Time",
        "Europe/Lisbon": "GMT Standard Time",
        "Europe/London": "GMT Standard Time",
        "Europe/Dublin": "GMT Standard Time",
        "Atlantic/Canary": "GMT Standard Time",
        "Africa/Ceuta": "Romance Standard Time",
        "America/Mexico_City": "Central Standard Time (Mexico)",
        "America/Bogota": "SA Pacific Standard Time",
        "America/Lima": "SA Pacific Standard Time",
        "America/Caracas": "Venezuela Standard Time",
        "America/Santiago": "Pacific SA Standard Time",
        "America/Argentina/Buenos_Aires": "Argentina Standard Time",
        "America/Buenos_Aires": "Argentina Standard Time",
        "America/Montevideo": "Montevideo Standard Time",
        "America/New_York": "Eastern Standard Time",
        "America/Chicago": "Central Standard Time",
        "America/Denver": "Mountain Standard Time",
        "America/Los_Angeles": "Pacific Standard Time",
        "UTC": "UTC",
        "GMT": "UTC"
    ]

    public static func windowsID(for tz: TimeZone = .current) -> String? {
        table[tz.identifier]
    }
}
