// SPDX-License-Identifier: MIT
import Foundation

/// Carpeta de una máquina virtual (`<nombre>.umbralvm`).
///
/// Contenido:
/// - `config.json`: configuración (sin contraseñas)
/// - `disk.qcow2`: disco dinámico (crece según se usa)
/// - `efi_vars.fd`: variables de UEFI
/// - `tpm/`: estado del TPM 2.0 virtual
/// - `install/`: medio de respuestas desatendidas (se borra al terminar)
/// - `exchange.img`: disco de intercambio de archivos (opcional)
/// - `snapshots/`: copias de las variables UEFI de cada instantánea
/// - `logs/`: registros de QEMU y swtpm
public struct VMBundle: Hashable, Sendable {
    public static let fileExtension = "umbralvm"
    public let url: URL

    public init(url: URL) { self.url = url }

    public var configURL: URL { url.appendingPathComponent("config.json") }
    public var diskURL: URL { url.appendingPathComponent("disk.qcow2") }
    public var efiVarsURL: URL { url.appendingPathComponent("efi_vars.fd") }
    public var tpmDirectory: URL { url.appendingPathComponent("tpm", isDirectory: true) }
    public var installDirectory: URL { url.appendingPathComponent("install", isDirectory: true) }
    public var unattendISOURL: URL { installDirectory.appendingPathComponent("umbral-unattend.iso") }
    public var exchangeDiskURL: URL { url.appendingPathComponent("exchange.img") }
    public var snapshotsDirectory: URL { url.appendingPathComponent("snapshots", isDirectory: true) }
    public var logsDirectory: URL { url.appendingPathComponent("logs", isDirectory: true) }
    public var qemuLogURL: URL { logsDirectory.appendingPathComponent("qemu.log") }
    public var swtpmLogURL: URL { logsDirectory.appendingPathComponent("swtpm.log") }
    public var installMarkerURL: URL { url.appendingPathComponent(".install-progress.json") }

    public func loadConfiguration() throws -> VMConfiguration {
        let data = try Data(contentsOf: configURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(VMConfiguration.self, from: data)
    }

    public func save(_ config: VMConfiguration) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(config)
        // Escritura atómica: si el Mac se apaga a mitad, no se corrompe.
        try data.write(to: configURL, options: [.atomic])
    }

    /// Espacio real ocupado en el Mac por la carpeta (archivos dispersos incluidos).
    public func allocatedBytes() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            if let v = try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey]),
               v.isRegularFile == true, let size = v.totalFileAllocatedSize {
                total += Int64(size)
            }
        }
        return total
    }

    public func diskAllocatedBytes() -> Int64 {
        guard let v = try? diskURL.resourceValues(forKeys: [.totalFileAllocatedSizeKey]),
              let size = v.totalFileAllocatedSize else { return 0 }
        return Int64(size)
    }
}

public enum LibraryError: LocalizedError {
    case notABundle(URL)
    case alreadyExists(String)
    case corruptConfiguration(String)

    public var errorDescription: String? {
        switch self {
        case let .notABundle(url): return L10n.tr("error.library.notABundle %@", url.lastPathComponent)
        case let .alreadyExists(name): return L10n.tr("error.library.exists %@", name)
        case let .corruptConfiguration(name): return L10n.tr("error.library.corrupt %@", name)
        }
    }
}

/// Biblioteca de máquinas en `~/Library/Application Support/Umbral/Machines`.
public final class VMLibrary: @unchecked Sendable {
    public let rootURL: URL
    public let cacheURL: URL

    public static var defaultRoot: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Umbral", isDirectory: true)
    }

    public init(root: URL = VMLibrary.defaultRoot) {
        rootURL = root.appendingPathComponent("Machines", isDirectory: true)
        cacheURL = root.appendingPathComponent("Cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: cacheURL, withIntermediateDirectories: true)
        // Los discos virtuales no deben indexarse con Spotlight.
        FileManager.default.createFile(atPath: rootURL.appendingPathComponent(".metadata_never_index").path, contents: nil)
    }

    /// Devuelve las máquinas válidas y la lista de carpetas que no se pudieron leer.
    public func loadAll() -> (machines: [(VMBundle, VMConfiguration)], failures: [String]) {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: nil)) ?? []
        var result: [(VMBundle, VMConfiguration)] = []
        var failures: [String] = []
        for item in items where item.pathExtension == VMBundle.fileExtension {
            let bundle = VMBundle(url: item)
            do {
                result.append((bundle, try bundle.loadConfiguration()))
            } catch {
                Log.error("No se pudo leer \(item.lastPathComponent): \(error)")
                failures.append(item.deletingPathExtension().lastPathComponent)
            }
        }
        result.sort { $0.1.createdAt < $1.1.createdAt }
        return (result, failures)
    }

    /// Nombre de carpeta seguro y único a partir del nombre visible.
    public func uniqueBundleURL(for name: String) -> URL {
        let base = VMLibrary.sanitizedFileName(name)
        var candidate = rootURL.appendingPathComponent("\(base).\(VMBundle.fileExtension)")
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = rootURL.appendingPathComponent("\(base) \(n).\(VMBundle.fileExtension)")
            n += 1
        }
        return candidate
    }

    public static func sanitizedFileName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\\0").union(.controlCharacters)
        let cleaned = name.unicodeScalars.map { invalid.contains($0) ? "-" : String($0) }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let noDots = cleaned.hasPrefix(".") ? "_" + cleaned.dropFirst() : cleaned
        return noDots.isEmpty ? "Windows" : String(noDots.prefix(80))
    }

    /// Crea la carpeta, el disco dinámico y las variables UEFI.
    public func create(_ config: VMConfiguration, tools: QEMUTools) async throws -> VMBundle {
        let fm = FileManager.default
        let bundle = VMBundle(url: uniqueBundleURL(for: config.name))
        try fm.createDirectory(at: bundle.url, withIntermediateDirectories: true)
        do {
            try fm.createDirectory(at: bundle.logsDirectory, withIntermediateDirectories: true)
            try fm.createDirectory(at: bundle.snapshotsDirectory, withIntermediateDirectories: true)
            try fm.createDirectory(at: bundle.tpmDirectory, withIntermediateDirectories: true)
            try bundle.save(config)
            // Disco qcow2 dinámico: ocupa solo lo que Windows escribe.
            try await Shell.runChecked(tools.qemuImg.path, [
                "create", "-f", "qcow2", "-o", "lazy_refcounts=on,cluster_size=65536",
                bundle.diskURL.path, "\(config.diskGB)G"
            ])
            try FirmwareFiles.prepareVariables(at: bundle.efiVarsURL, tools: tools)
            Log.info("Máquina creada: \(bundle.url.lastPathComponent)")
            return bundle
        } catch {
            try? fm.removeItem(at: bundle.url)
            throw error
        }
    }

    public func delete(_ bundle: VMBundle) throws {
        // Se mueve a la Papelera para que el borrado se pueda deshacer.
        try FileManager.default.trashItem(at: bundle.url, resultingItemURL: nil)
    }

    /// Clona una máquina apagada. En APFS la copia es instantánea y no
    /// ocupa espacio adicional hasta que las máquinas divergen.
    public func clone(_ bundle: VMBundle, newName: String) throws -> VMBundle {
        var config = try bundle.loadConfiguration()
        let target = VMBundle(url: uniqueBundleURL(for: newName))
        try FileManager.default.copyItem(at: bundle.url, to: target.url)
        config.id = UUID()
        config.name = newName
        config.createdAt = Date()
        config.macAddress = VMConfiguration.randomMACAddress()
        // El puerto y la clave del puente se conservan: Windows los tiene
        // guardados. Por eso un clon y su original no pueden usar el puente
        // a la vez (Umbral lo avisa si ocurre).
        try target.save(config)
        // La copia no hereda instantáneas de UEFI ni registros.
        try? FileManager.default.removeItem(at: target.logsDirectory)
        try? FileManager.default.createDirectory(at: target.logsDirectory, withIntermediateDirectories: true)
        return target
    }

    /// Importa una carpeta `.umbralvm` (copia o movimiento).
    public func importBundle(from source: URL, move: Bool) throws -> VMBundle {
        let src = VMBundle(url: source)
        guard source.pathExtension == VMBundle.fileExtension,
              FileManager.default.fileExists(atPath: src.configURL.path) else {
            throw LibraryError.notABundle(source)
        }
        var config: VMConfiguration
        do { config = try src.loadConfiguration() } catch {
            throw LibraryError.corruptConfiguration(source.lastPathComponent)
        }
        if loadAll().machines.contains(where: { $0.1.id == config.id }) {
            // Misma identidad que una máquina existente: se le da una nueva.
            config.id = UUID()
            config.macAddress = VMConfiguration.randomMACAddress()
        }
        let target = VMBundle(url: uniqueBundleURL(for: config.name))
        if move {
            try FileManager.default.moveItem(at: source, to: target.url)
        } else {
            try FileManager.default.copyItem(at: source, to: target.url)
        }
        try target.save(config)
        return target
    }

    /// Exporta a un archivo ZIP (copia de seguridad) usando `ditto`,
    /// que conserva los archivos dispersos y los atributos.
    public func export(_ bundle: VMBundle, to zipURL: URL) async throws {
        try await Shell.runChecked("/usr/bin/ditto", [
            "-c", "-k", "--sequesterRsrc", "--keepParent", bundle.url.path, zipURL.path
        ])
    }

    /// Restaura una copia de seguridad ZIP creada con `export`.
    public func importArchive(_ zipURL: URL) async throws -> VMBundle {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("umbral-import-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        try await Shell.runChecked("/usr/bin/ditto", ["-x", "-k", zipURL.path, temp.path])
        let items = try FileManager.default.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil)
        guard let bundleURL = items.first(where: { $0.pathExtension == VMBundle.fileExtension }) else {
            throw LibraryError.notABundle(zipURL)
        }
        return try importBundle(from: bundleURL, move: true)
    }
}
