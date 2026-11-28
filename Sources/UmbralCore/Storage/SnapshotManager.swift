// SPDX-License-Identifier: MIT
import Foundation

public struct Snapshot: Identifiable, Hashable, Sendable {
    public var id: String { tag }
    public var tag: String
    public var name: String
    public var date: Date?
    public var vmSizeBytes: Int64

    /// Instantánea creada automáticamente al apagar.
    public var isAutomatic: Bool { tag.hasPrefix(SnapshotManager.autoPrefix) }
}

public enum SnapshotError: LocalizedError {
    case machineRunning
    case invalidName

    public var errorDescription: String? {
        switch self {
        case .machineRunning: return L10n.tr("error.snapshot.running")
        case .invalidName: return L10n.tr("error.snapshot.name")
        }
    }
}

/// Instantáneas del disco con la máquina apagada (instantáneas internas de
/// qcow2 mediante `qemu-img`). Junto a cada una se guarda una copia de las
/// variables UEFI para que el orden de arranque coincida al restaurar.
///
/// Las instantáneas en caliente (con la memoria) no están disponibles
/// porque el disco NVMe de QEMU no admite migración de estado.
public struct SnapshotManager {
    public let bundle: VMBundle
    public let tools: QEMUTools

    public init(bundle: VMBundle, tools: QEMUTools) {
        self.bundle = bundle
        self.tools = tools
    }

    static let autoPrefix = "umbralauto-"

    /// Etiqueta interna segura: "umbral-<fecha>-<aleatorio>".
    static func makeTag(automatic: Bool = false) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return (automatic ? autoPrefix : "umbral-") + "\(f.string(from: Date()))-\(Int.random(in: 1000...9999))"
    }

    /// Crea una instantánea automática y borra las automáticas más antiguas
    /// para conservar solo `keep`. Las instantáneas manuales no se tocan.
    @discardableResult
    public func createAutomatic(name: String, keep: Int) async throws -> Snapshot {
        let snap = try await create(name: name, automatic: true)
        let autos = try await list().filter(\.isAutomatic)
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        for old in autos.dropFirst(max(1, keep)) { try? await delete(old) }
        return snap
    }

    private var namesURL: URL { bundle.snapshotsDirectory.appendingPathComponent("names.json") }

    private func loadNames() -> [String: String] {
        guard let data = try? Data(contentsOf: namesURL),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return dict
    }

    private func saveNames(_ names: [String: String]) throws {
        try FileManager.default.createDirectory(at: bundle.snapshotsDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(names).write(to: namesURL, options: .atomic)
    }

    public func list() async throws -> [Snapshot] {
        let r = try await Shell.runChecked(tools.qemuImg.path, ["snapshot", "-l", "-U", bundle.diskURL.path])
        let names = loadNames()
        return Self.parseList(r.stdout).map { snap in
            var s = snap
            s.name = names[snap.tag] ?? snap.tag
            return s
        }
    }

    /// Analiza la tabla de `qemu-img snapshot -l`:
    /// ```
    /// Snapshot list:
    /// ID        TAG               VM SIZE                DATE     VM CLOCK     ICOUNT
    /// 1         umbral-2026...        0 B 2026-11-28 10:00:00 00:00:00.000          0
    /// ```
    public static func parseList(_ output: String) -> [Snapshot] {
        var result: [Snapshot] = []
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        for line in output.split(separator: "\n") {
            let cols = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard cols.count >= 5, Int(cols[0]) != nil else { continue }
            let tag = cols[1]
            var date: Date?
            if let idx = cols.firstIndex(where: { $0.count == 10 && $0.contains("-") && $0.first?.isNumber == true }),
               idx + 1 < cols.count {
                date = dateFormatter.date(from: cols[idx] + " " + cols[idx + 1])
            }
            result.append(Snapshot(tag: tag, name: tag, date: date, vmSizeBytes: 0))
        }
        return result
    }

    public func create(name: String, automatic: Bool = false) async throws -> Snapshot {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 100 else { throw SnapshotError.invalidName }
        let tag = Self.makeTag(automatic: automatic)
        try await Shell.runChecked(tools.qemuImg.path, ["snapshot", "-c", tag, bundle.diskURL.path])
        try FileManager.default.createDirectory(at: bundle.snapshotsDirectory, withIntermediateDirectories: true)
        let varsCopy = bundle.snapshotsDirectory.appendingPathComponent("\(tag).efi_vars.fd")
        try? FileManager.default.removeItem(at: varsCopy)
        try? FileManager.default.copyItem(at: bundle.efiVarsURL, to: varsCopy)
        var names = loadNames()
        names[tag] = clean
        try saveNames(names)
        return Snapshot(tag: tag, name: clean, date: Date(), vmSizeBytes: 0)
    }

    public func restore(_ snapshot: Snapshot) async throws {
        try await Shell.runChecked(tools.qemuImg.path, ["snapshot", "-a", snapshot.tag, bundle.diskURL.path])
        let varsCopy = bundle.snapshotsDirectory.appendingPathComponent("\(snapshot.tag).efi_vars.fd")
        if FileManager.default.fileExists(atPath: varsCopy.path) {
            try? FileManager.default.removeItem(at: bundle.efiVarsURL)
            try FileManager.default.copyItem(at: varsCopy, to: bundle.efiVarsURL)
        }
    }

    public func delete(_ snapshot: Snapshot) async throws {
        try await Shell.runChecked(tools.qemuImg.path, ["snapshot", "-d", snapshot.tag, bundle.diskURL.path])
        try? FileManager.default.removeItem(at: bundle.snapshotsDirectory.appendingPathComponent("\(snapshot.tag).efi_vars.fd"))
        var names = loadNames()
        names.removeValue(forKey: snapshot.tag)
        try? saveNames(names)
    }

    /// Amplía el disco virtual (solo crecer). Windows ampliará C: en el
    /// siguiente arranque mediante el agente de Umbral.
    public func resizeDisk(toGB gb: Int) async throws {
        try await Shell.runChecked(tools.qemuImg.path, ["resize", bundle.diskURL.path, "\(gb)G"])
    }

    /// Comprueba la integridad del disco qcow2.
    public func check() async throws -> String {
        let r = try await Shell.run(tools.qemuImg.path, ["check", "-U", bundle.diskURL.path])
        return r.stdout + r.stderr
    }
}
