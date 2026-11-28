// SPDX-License-Identifier: MIT
import Foundation

/// Disco de intercambio de archivos entre el Mac y Windows.
///
/// Es una imagen de disco (exFAT) que en cada momento está conectada a un
/// solo sistema: o a Windows (como memoria USB) o al Mac (montada en el
/// Finder). Umbral se encarga de desconectarla de uno antes de conectarla
/// al otro, para que nunca la usen los dos a la vez y no se corrompa.
public final class ExchangeDisk: @unchecked Sendable {
    public enum Location: Equatable, Sendable {
        case notCreated
        case detached
        case inWindows
        case onMac(URL)
    }

    public enum ExchangeError: LocalizedError {
        case attachFailed(String)
        public var errorDescription: String? {
            switch self {
            case let .attachFailed(d): return L10n.tr("error.exchange.attach %@", d)
            }
        }
    }

    public static let volumeName = "INTERCAMBIO"
    static let qmpID = "umbralxchg"

    public let bundle: VMBundle
    public private(set) var location: Location
    private var macDevice: String?

    public init(bundle: VMBundle) {
        self.bundle = bundle
        location = FileManager.default.fileExists(atPath: bundle.exchangeDiskURL.path) ? .detached : .notCreated
    }

    /// Crea la imagen en blanco y la formatea en exFAT (lo leen macOS y
    /// Windows sin controladores adicionales). Es un archivo disperso:
    /// solo ocupa lo que se copia en él.
    public func create(sizeGB: Int) async throws {
        let url = bundle.exchangeDiskURL
        let fm = FileManager.default
        try? fm.removeItem(at: url)
        fm.createFile(atPath: url.path, contents: nil)
        let h = try FileHandle(forWritingTo: url)
        try h.truncate(atOffset: UInt64(sizeGB) * 1024 * 1024 * 1024)
        try h.close()

        let dev = try await attachRaw(url, mount: false)
        defer { Task { _ = try? await Shell.run("/usr/bin/hdiutil", ["detach", dev, "-force"]) } }
        try await Shell.runChecked("/usr/sbin/diskutil", ["eraseDisk", "ExFAT", Self.volumeName, "MBRFormat", dev])
        _ = try? await Shell.run("/usr/bin/hdiutil", ["detach", dev, "-force"])
        location = .detached
    }

    private func attachRaw(_ url: URL, mount: Bool) async throws -> String {
        var args = ["attach", "-imagekey", "diskimage-class=CRawDiskImage", "-plist", "-noverify"]
        if mount { args += ["-nobrowse"] } else { args += ["-nomount"] }
        args.append(url.path)
        let r = try await Shell.run("/usr/bin/hdiutil", args)
        guard r.succeeded,
              let plist = try? PropertyListSerialization.propertyList(from: Data(r.stdout.utf8), format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]],
              let dev = entities.compactMap({ $0["dev-entry"] as? String }).sorted().first else {
            throw ExchangeError.attachFailed(r.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        macDevice = dev
        if mount, let mp = entities.compactMap({ $0["mount-point"] as? String }).first {
            location = .onMac(URL(fileURLWithPath: mp, isDirectory: true))
        }
        return dev
    }

    /// Monta el disco en el Mac. Si estaba en Windows, primero lo retira.
    public func moveToMac(qmp: QMPClient?) async throws -> URL {
        if location == .inWindows, let qmp {
            try await qmp.detachUSBDisk(id: Self.qmpID)
            location = .detached
        }
        if case let .onMac(url) = location { return url }
        // Sin -nobrowse para que aparezca en el Finder.
        let r = try await Shell.run("/usr/bin/hdiutil", [
            "attach", "-imagekey", "diskimage-class=CRawDiskImage", "-plist", "-noverify", bundle.exchangeDiskURL.path
        ])
        guard r.succeeded,
              let plist = try? PropertyListSerialization.propertyList(from: Data(r.stdout.utf8), format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]],
              let mp = entities.compactMap({ $0["mount-point"] as? String }).first else {
            throw ExchangeError.attachFailed(r.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        macDevice = entities.compactMap({ $0["dev-entry"] as? String }).sorted().first
        let url = URL(fileURLWithPath: mp, isDirectory: true)
        location = .onMac(url)
        return url
    }

    /// Expulsa el disco del Mac y lo conecta a Windows.
    public func moveToWindows(qmp: QMPClient) async throws {
        try await ejectFromMac()
        try await qmp.attachUSBDisk(id: Self.qmpID, imagePath: bundle.exchangeDiskURL.path, readOnly: false)
        location = .inWindows
    }

    public func ejectFromMac() async throws {
        if case .onMac = location, let dev = macDevice {
            try await Shell.runChecked("/usr/bin/hdiutil", ["detach", dev])
            macDevice = nil
            location = .detached
        }
    }

    /// Llamar cuando la máquina se apaga: el disco deja de estar en Windows.
    public func machineStopped() {
        if location == .inWindows { location = .detached }
    }
}
