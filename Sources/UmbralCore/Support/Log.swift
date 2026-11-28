// SPDX-License-Identifier: MIT
import Foundation
import os

/// Registro de diagnóstico.
///
/// Escribe en el registro unificado de macOS y en
/// `~/Library/Logs/Umbral/umbral.log` (rotación a 5 MB).
/// Nunca se registran pulsaciones de teclado, contraseñas ni el
/// contenido del portapapeles.
public final class Log: @unchecked Sendable {
    public static let shared = Log()

    private let logger = Logger(subsystem: "org.umbral.Umbral", category: "app")
    private let queue = DispatchQueue(label: "org.umbral.log")
    private let maxBytes = 5 * 1024 * 1024
    public let fileURL: URL

    private init() {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Umbral", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("umbral.log")
    }

    public static func info(_ message: String) { shared.write("INFO", message) }
    public static func warn(_ message: String) { shared.write("WARN", message) }
    public static func error(_ message: String) { shared.write("ERROR", message) }

    private func write(_ level: String, _ message: String) {
        let clean = Log.redact(message)
        switch level {
        case "ERROR": logger.error("\(clean, privacy: .public)")
        case "WARN": logger.warning("\(clean, privacy: .public)")
        default: logger.info("\(clean, privacy: .public)")
        }
        let stamp = ISO8601DateFormatter().string(from: Date())
        let line = "\(stamp) [\(level)] \(clean)\n"
        queue.async { [fileURL, maxBytes] in
            let fm = FileManager.default
            if let attrs = try? fm.attributesOfItem(atPath: fileURL.path),
               let size = attrs[.size] as? Int, size > maxBytes {
                let old = fileURL.deletingPathExtension().appendingPathExtension("1.log")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: fileURL, to: old)
            }
            if !fm.fileExists(atPath: fileURL.path) {
                fm.createFile(atPath: fileURL.path, contents: nil)
            }
            if let handle = try? FileHandle(forWritingTo: fileURL) {
                handle.seekToEndOfFile()
                handle.write(Data(line.utf8))
                try? handle.close()
            }
        }
    }

    /// Sustituye el nombre de la carpeta personal por "~" para no
    /// guardar el nombre de usuario en los registros.
    public static func redact(_ text: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return text.replacingOccurrences(of: home, with: "~")
    }
}
