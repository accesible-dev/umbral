// SPDX-License-Identifier: MIT
import Foundation

public struct ShellResult: Sendable {
    public let status: Int32
    public let stdout: String
    public let stderr: String
    public var succeeded: Bool { status == 0 }
}

public enum ShellError: LocalizedError {
    case failed(command: String, status: Int32, stderr: String)
    case notFound(String)

    public var errorDescription: String? {
        switch self {
        case let .failed(command, status, stderr):
            let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return L10n.tr("error.shell.failed %@ %ld %@", command, Int(status), detail.isEmpty ? "-" : detail)
        case let .notFound(tool):
            return L10n.tr("error.shell.notFound %@", tool)
        }
    }
}

/// Contenedor para recoger la salida de un proceso desde otro hilo.
/// Cada instancia la escribe un solo hilo y se lee después de `group.notify`.
private final class DataBox: @unchecked Sendable {
    var data = Data()
}

/// Ejecuta herramientas del sistema (hdiutil, qemu-img, diskutil...)
/// sin pasar por un intérprete de órdenes, de modo que los argumentos
/// nunca se interpretan como código.
public enum Shell {
    @discardableResult
    public static func run(_ executable: String, _ arguments: [String],
                           input: Data? = nil) async throws -> ShellResult {
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            throw ShellError.notFound(executable)
        }
        return try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe
            if let input {
                let inPipe = Pipe()
                process.standardInput = inPipe
                inPipe.fileHandleForWriting.write(input)
                try? inPipe.fileHandleForWriting.close()
            } else {
                process.standardInput = FileHandle.nullDevice
            }

            // Se leen las salidas en paralelo para evitar bloqueos cuando
            // el proceso escribe más de lo que cabe en la tubería.
            let group = DispatchGroup()
            let outBox = DataBox()
            let errBox = DataBox()
            group.enter()
            DispatchQueue.global().async {
                outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }
            group.enter()
            DispatchQueue.global().async {
                errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }

            process.terminationHandler = { proc in
                group.notify(queue: .global()) {
                    continuation.resume(returning: ShellResult(
                        status: proc.terminationStatus,
                        stdout: String(decoding: outBox.data, as: UTF8.self),
                        stderr: String(decoding: errBox.data, as: UTF8.self)))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    /// Igual que `run`, pero lanza un error si el estado no es 0.
    @discardableResult
    public static func runChecked(_ executable: String, _ arguments: [String],
                                  input: Data? = nil) async throws -> ShellResult {
        let result = try await run(executable, arguments, input: input)
        guard result.succeeded else {
            let name = (executable as NSString).lastPathComponent
            throw ShellError.failed(command: name, status: result.status, stderr: result.stderr)
        }
        return result
    }
}
