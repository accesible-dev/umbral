// SPDX-License-Identifier: MIT
import Foundation

public enum UpdateError: LocalizedError {
    case noDMG
    case checksumMissing
    case checksumMismatch
    case appNotFound
    case wrongApp(String)
    case wrongVersion(expected: String, found: String)
    case signatureInvalid(String)
    case notWritable(String)

    public var errorDescription: String? {
        switch self {
        case .noDMG: return L10n.tr("update.error.noDMG")
        case .checksumMissing: return L10n.tr("update.error.noChecksum")
        case .checksumMismatch: return L10n.tr("update.error.checksum")
        case .appNotFound: return L10n.tr("update.error.appNotFound")
        case let .wrongApp(id): return L10n.tr("update.error.wrongApp %@", id)
        case let .wrongVersion(expected, found): return L10n.tr("update.error.version %@ %@", expected, found)
        case let .signatureInvalid(detail): return L10n.tr("update.error.signature %@", detail)
        case let .notWritable(path): return L10n.tr("update.error.notWritable %@", path)
        }
    }
}

/// Descarga, comprueba e instala una versión nueva de Umbral.
///
/// 1. Descarga el DMG y su archivo `.sha256` de GitHub Releases.
/// 2. Comprueba la suma SHA-256.
/// 3. Monta el DMG en solo lectura y copia `Umbral.app` a una carpeta de
///    preparación.
/// 4. Comprueba identificador, versión y firma de código de la copia.
/// 5. Un pequeño guion espera a que Umbral se cierre, sustituye la app
///    (guardando la anterior hasta que la copia termina bien) y la vuelve
///    a abrir.
public final class UpdateInstaller: @unchecked Sendable {
    public let bundleIdentifier: String
    public let workDirectory: URL

    public init(bundleIdentifier: String = "org.umbral.Umbral",
                workDirectory: URL = VMLibrary.defaultRoot.appendingPathComponent("Updates", isDirectory: true)) {
        self.bundleIdentifier = bundleIdentifier
        self.workDirectory = workDirectory
    }

    /// Lee la suma de un archivo como el que crea `shasum -a 256`:
    /// "<64 hex>  ruta/archivo.dmg".
    public static func parseChecksumFile(_ text: String) -> String? {
        let first = text.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).first.map(String.init) ?? ""
        let hex = first.lowercased()
        guard hex.count == 64, hex.allSatisfy({ $0.isHexDigit }) else { return nil }
        return hex
    }

    /// ¿Se puede sustituir la app en su ubicación actual?
    /// No es posible si macOS la ejecuta desde una copia aislada
    /// ("App Translocation") o si la carpeta no admite escritura.
    public static func canReplace(appAt url: URL) -> Bool {
        if url.path.contains("/AppTranslocation/") { return false }
        let parent = url.deletingLastPathComponent().path
        return FileManager.default.isWritableFile(atPath: parent)
            && FileManager.default.isWritableFile(atPath: url.path)
    }

    /// Descarga y prepara la nueva versión. Devuelve la ruta de la app
    /// preparada, lista para `scheduleInstall`.
    public func prepare(_ release: UpdateChecker.Release,
                        progress: @escaping (DownloadProgress) -> Void) async throws -> URL {
        guard let dmgURL = release.dmgURL else { throw UpdateError.noDMG }
        guard let shaURL = release.sha256URL else { throw UpdateError.checksumMissing }
        let fm = FileManager.default
        try? fm.removeItem(at: workDirectory)
        try fm.createDirectory(at: workDirectory, withIntermediateDirectories: true)

        // Suma publicada
        let (shaData, _) = try await URLSession.shared.data(from: shaURL)
        guard let expected = Self.parseChecksumFile(String(decoding: shaData, as: UTF8.self)) else {
            throw UpdateError.checksumMissing
        }

        // DMG
        let dmg = workDirectory.appendingPathComponent("Umbral-\(release.version).dmg")
        _ = try await FileDownloader().download(dmgURL, to: dmg, progress: progress)
        let actual = try await Task.detached(priority: .userInitiated) { try Checksum.sha256(of: dmg) }.value
        guard actual == expected else {
            try? fm.removeItem(at: dmg)
            throw UpdateError.checksumMismatch
        }

        // Copia de la app desde el DMG
        let staged = workDirectory.appendingPathComponent("Umbral.app", isDirectory: true)
        try await copyApp(fromDMG: dmg, to: staged)
        try? fm.removeItem(at: dmg)

        // Comprobaciones de la copia
        let info = staged.appendingPathComponent("Contents/Info.plist")
        guard let plist = NSDictionary(contentsOf: info) as? [String: Any] else { throw UpdateError.appNotFound }
        let id = (plist["CFBundleIdentifier"] as? String) ?? "?"
        guard id == bundleIdentifier else { throw UpdateError.wrongApp(id) }
        let version = (plist["CFBundleShortVersionString"] as? String) ?? "?"
        guard version == release.version else { throw UpdateError.wrongVersion(expected: release.version, found: version) }
        let sig = try await Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", staged.path])
        guard sig.succeeded else {
            throw UpdateError.signatureInvalid(sig.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        Log.info("Actualización \(release.version) preparada")
        return staged
    }

    private func copyApp(fromDMG dmg: URL, to staged: URL) async throws {
        let attach = try await Shell.runChecked("/usr/bin/hdiutil", [
            "attach", "-readonly", "-nobrowse", "-noverify", "-noautoopen",
            "-mountrandom", NSTemporaryDirectory(), "-plist", dmg.path
        ])
        guard let plist = try? PropertyListSerialization.propertyList(from: Data(attach.stdout.utf8), format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]],
              let mount = entities.compactMap({ $0["mount-point"] as? String }).first else {
            throw UpdateError.appNotFound
        }
        let device = entities.compactMap { $0["dev-entry"] as? String }.sorted().first
        defer {
            if let device {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
                p.arguments = ["detach", device, "-force"]
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                try? p.run()
                p.waitUntilExit()
            }
        }
        guard let app = DiskImageInspector.find("Umbral.app", in: URL(fileURLWithPath: mount, isDirectory: true)) else {
            throw UpdateError.appNotFound
        }
        try? FileManager.default.removeItem(at: staged)
        try await Shell.runChecked("/usr/bin/ditto", [app.path, staged.path])
    }

    /// Guion que sustituye la app cuando Umbral se cierra.
    public static let installScript = """
    #!/bin/bash
    # Umbral: instala una actualización cuando la app se ha cerrado.
    PID="$1"; NEW="$2"; TARGET="$3"; RELAUNCH="$4"
    for i in $(seq 1 240); do kill -0 "$PID" 2>/dev/null || break; sleep 0.5; done
    BACKUP="${TARGET%.app}.anterior.app"
    rm -rf "$BACKUP"
    if mv "$TARGET" "$BACKUP" && /usr/bin/ditto "$NEW" "$TARGET"; then
      rm -rf "$BACKUP" "$NEW"
      /usr/bin/xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null
    else
      rm -rf "$TARGET"
      mv "$BACKUP" "$TARGET"
    fi
    if [ "$RELAUNCH" = "1" ]; then /usr/bin/open "$TARGET"; fi
    """

    /// Lanza el guion de instalación, que espera a que este proceso termine.
    /// Después hay que cerrar Umbral (si `relaunch` es verdadero, el guion
    /// lo vuelve a abrir).
    public func scheduleInstall(stagedApp: URL, target: URL, relaunch: Bool) throws {
        guard Self.canReplace(appAt: target) else { throw UpdateError.notWritable(target.path) }
        let script = workDirectory.appendingPathComponent("instalar.sh")
        try Data(Self.installScript.utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [script.path, String(ProcessInfo.processInfo.processIdentifier),
                       stagedApp.path, target.path, relaunch ? "1" : "0"]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        Log.info("Instalación de la actualización programada (reabrir: \(relaunch))")
    }
}
