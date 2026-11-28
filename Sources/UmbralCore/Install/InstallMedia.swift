// SPDX-License-Identifier: MIT
import Foundation

public enum InstallMediaError: LocalizedError {
    case notWindowsARM(String)
    case notMountable(String)
    case virtioIncomplete

    public var errorDescription: String? {
        switch self {
        case let .notWindowsARM(detail): return L10n.tr("error.iso.notARM %@", detail)
        case let .notMountable(detail): return L10n.tr("error.iso.mount %@", detail)
        case .virtioIncomplete: return L10n.tr("error.virtio.incomplete")
        }
    }
}

/// Información obtenida al inspeccionar una ISO de Windows.
public struct WindowsISOInfo: Sendable, Equatable {
    public var isARM64: Bool
    public var languageTag: String?
    public var hasInstallImage: Bool
}

/// Monta imágenes en solo lectura con `hdiutil` (sin mostrarlas en el
/// Finder) para comprobar su contenido.
public enum DiskImageInspector {
    static let hdiutil = "/usr/bin/hdiutil"

    /// Monta, ejecuta `body` con el punto de montaje y desmonta siempre.
    public static func withMounted<T>(_ image: URL, _ body: (URL) throws -> T) async throws -> T {
        let result = try await Shell.run(hdiutil, [
            "attach", "-readonly", "-nobrowse", "-noverify", "-noautoopen",
            "-mountrandom", NSTemporaryDirectory(), "-plist", image.path
        ])
        guard result.succeeded else {
            throw InstallMediaError.notMountable(result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard let plist = try? PropertyListSerialization.propertyList(from: Data(result.stdout.utf8), format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]] else {
            throw InstallMediaError.notMountable("plist")
        }
        let mountPoints = entities.compactMap { $0["mount-point"] as? String }
        let devices = entities.compactMap { $0["dev-entry"] as? String }
        defer {
            if let dev = devices.first {
                // Se espera a desmontar para no dejar la imagen bloqueada.
                let p = Process()
                p.executableURL = URL(fileURLWithPath: hdiutil)
                p.arguments = ["detach", dev, "-force"]
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                try? p.run()
                p.waitUntilExit()
            }
        }
        guard let mount = mountPoints.first else { throw InstallMediaError.notMountable("mount-point") }
        return try body(URL(fileURLWithPath: mount, isDirectory: true))
    }

    /// Busca un archivo sin distinguir mayúsculas (las ISO de Windows usan
    /// nombres en minúsculas, pero no siempre).
    static func find(_ relative: String, in root: URL) -> URL? {
        var current = root
        for part in relative.split(separator: "/") {
            guard let items = try? FileManager.default.contentsOfDirectory(atPath: current.path),
                  let match = items.first(where: { $0.lowercased() == part.lowercased() }) else { return nil }
            current = current.appendingPathComponent(match)
        }
        return current
    }

    /// Comprueba que la ISO sea de Windows para ARM64 y averigua su idioma
    /// leyendo `sources/lang.ini`.
    public static func inspectWindowsISO(_ iso: URL) async throws -> WindowsISOInfo {
        try await withMounted(iso) { root in
            let arm = find("efi/boot/bootaa64.efi", in: root) != nil
            let install = find("sources/install.wim", in: root) != nil || find("sources/install.esd", in: root) != nil
            var lang: String?
            if let ini = find("sources/lang.ini", in: root),
               let data = try? Data(contentsOf: ini) {
                lang = parseLangIni(data)
            }
            return WindowsISOInfo(isARM64: arm, languageTag: lang, hasInstallImage: install)
        }
    }

    /// `lang.ini` suele estar en UTF-16 con BOM. Formato:
    /// ```
    /// [Available UI Languages]
    /// es-es = 3
    /// ```
    public static func parseLangIni(_ data: Data) -> String? {
        let text: String
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            text = String(data: data, encoding: .utf16) ?? ""
        } else {
            text = String(decoding: data, as: UTF8.self)
        }
        var inSection = false
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                inSection = line.lowercased() == "[available ui languages]"
                continue
            }
            if inSection, let eq = line.firstIndex(of: "=") {
                let tag = line[..<eq].trimmingCharacters(in: .whitespaces)
                let parts = tag.split(separator: "-")
                if parts.count == 2 {
                    return "\(parts[0].lowercased())-\(parts[1].uppercased())"
                }
            }
        }
        return nil
    }

    /// Comprueba que la ISO de virtio-win contiene los controladores ARM64.
    public static func verifyVirtioISO(_ iso: URL) async throws {
        let ok = try await withMounted(iso) { root in
            find("NetKVM/w11/ARM64", in: root) != nil
        }
        if !ok { throw InstallMediaError.virtioIncomplete }
    }
}

/// Crea la ISO pequeña con `autounattend.xml` y los guiones de Umbral.
public enum UnattendMediaBuilder {
    public static func build(config: VMConfiguration, account: WindowsAccount, bundle: VMBundle) async throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: bundle.installDirectory, withIntermediateDirectories: true)
        let staging = bundle.installDirectory.appendingPathComponent("staging", isDirectory: true)
        try? fm.removeItem(at: staging)
        let umbralDir = staging.appendingPathComponent("umbral", isDirectory: true)
        try fm.createDirectory(at: umbralDir, withIntermediateDirectories: true)
        // Solo el propietario puede leer estos archivos (contienen la contraseña).
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: bundle.installDirectory.path)
        defer { try? fm.removeItem(at: staging) }

        let xml = UnattendGenerator(config: config, account: account).makeXML()
        try Data(xml.utf8).write(to: staging.appendingPathComponent("autounattend.xml"))
        try GuestScripts.encode(GuestScripts.firstLogon).write(to: umbralDir.appendingPathComponent("firstlogon.ps1"))
        try GuestScripts.encode(GuestScripts.agent).write(to: umbralDir.appendingPathComponent("agent.ps1"))
        try GuestScripts.encode(GuestScripts.mapShare).write(to: umbralDir.appendingPathComponent("conectar-carpeta-mac.ps1"))
        try Data(GuestScripts.configJSON(for: config).utf8).write(to: umbralDir.appendingPathComponent("umbral-config.json"))

        let iso = bundle.unattendISOURL
        try? fm.removeItem(at: iso)
        try await Shell.runChecked("/usr/bin/hdiutil", [
            "makehybrid", "-iso", "-joliet", "-default-volume-name", "UMBRAL",
            "-o", iso.path, staging.path
        ])
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: iso.path)
        return iso
    }

    /// Borra el medio de instalación (contiene la contraseña).
    public static func remove(from bundle: VMBundle) {
        try? FileManager.default.removeItem(at: bundle.installDirectory)
    }
}
