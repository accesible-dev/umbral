// SPDX-License-Identifier: MIT
import Foundation

/// Ubicación de los ejecutables y firmware de QEMU.
///
/// Orden de búsqueda:
/// 1. Copia integrada en `Umbral.app/Contents/MacOS` y `Contents/Resources/qemu`
///    (la incluye la compilación automática de GitHub Actions).
/// 2. Homebrew en `/opt/homebrew`.
public struct QEMUTools: Sendable, Equatable {
    public var qemuSystem: URL
    public var qemuImg: URL
    public var swtpm: URL?
    public var firmwareCode: URL
    public var firmwareVarsTemplate: URL
    public var isBundled: Bool

    public enum LocateError: LocalizedError {
        case missing([String])
        public var errorDescription: String? {
            switch self {
            case let .missing(items): return L10n.tr("error.qemu.missing %@", items.joined(separator: ", "))
            }
        }
    }

    public static func locate(bundle: Bundle = .main) throws -> QEMUTools {
        let fm = FileManager.default
        var candidates: [(bin: URL, share: URL, bundled: Bool)] = []
        if let exeDir = bundle.executableURL?.deletingLastPathComponent(),
           let resources = bundle.resourceURL {
            candidates.append((exeDir, resources.appendingPathComponent("qemu", isDirectory: true), true))
        }
        candidates.append((URL(fileURLWithPath: "/opt/homebrew/bin"),
                           URL(fileURLWithPath: "/opt/homebrew/share/qemu"), false))

        var missing: [String] = []
        for c in candidates {
            let system = c.bin.appendingPathComponent("qemu-system-aarch64")
            let img = c.bin.appendingPathComponent("qemu-img")
            let code = c.share.appendingPathComponent("edk2-aarch64-code.fd")
            let vars = c.share.appendingPathComponent("edk2-arm-vars.fd")
            let checks = [system, img, code, vars]
            let absent = checks.filter { !fm.fileExists(atPath: $0.path) }
            if absent.isEmpty {
                let tpm = c.bin.appendingPathComponent("swtpm")
                return QEMUTools(qemuSystem: system, qemuImg: img,
                                 swtpm: fm.isExecutableFile(atPath: tpm.path) ? tpm : nil,
                                 firmwareCode: code, firmwareVarsTemplate: vars, isBundled: c.bundled)
            }
            if missing.isEmpty { missing = absent.map(\.lastPathComponent) }
        }
        throw LocateError.missing(missing)
    }

    /// Versión de QEMU (para el diagnóstico).
    public func version() async -> String {
        guard let r = try? await Shell.run(qemuSystem.path, ["--version"]) else { return "?" }
        return r.stdout.split(separator: "\n").first.map(String.init) ?? "?"
    }
}

enum FirmwareFiles {
    /// Copia la plantilla de variables UEFI. QEMU exige que las dos
    /// memorias flash (código y variables) tengan el mismo tamaño, así
    /// que se ajusta el archivo al tamaño del código.
    static func prepareVariables(at url: URL, tools: QEMUTools) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
        try fm.copyItem(at: tools.firmwareVarsTemplate, to: url)
        let codeSize = (try fm.attributesOfItem(atPath: tools.firmwareCode.path)[.size] as? NSNumber)?.uint64Value ?? 0
        let varsSize = (try fm.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.uint64Value ?? 0
        if codeSize > varsSize {
            let handle = try FileHandle(forWritingTo: url)
            try handle.truncate(atOffset: codeSize)
            try handle.close()
        }
    }
}
