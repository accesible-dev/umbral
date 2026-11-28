// SPDX-License-Identifier: MIT
import Foundation
import CryptoKit

public struct DownloadProgress: Sendable, Equatable {
    public var bytesWritten: Int64
    public var totalBytes: Int64
    public var bytesPerSecond: Double

    public var fraction: Double {
        totalBytes > 0 ? min(1, Double(bytesWritten) / Double(totalBytes)) : 0
    }

    /// Segundos restantes estimados.
    public var remainingSeconds: Double? {
        guard bytesPerSecond > 1, totalBytes > bytesWritten else { return nil }
        return Double(totalBytes - bytesWritten) / bytesPerSecond
    }
}

public enum DownloadError: LocalizedError {
    case http(Int)
    case cancelled
    case checksumMismatch(expected: String, actual: String)
    case insufficientSpace(neededGB: Int, freeGB: Int)

    public var errorDescription: String? {
        switch self {
        case let .http(code): return L10n.tr("error.download.http %ld", code)
        case .cancelled: return L10n.tr("error.download.cancelled")
        case .checksumMismatch: return L10n.tr("error.download.checksum")
        case let .insufficientSpace(needed, free): return L10n.tr("error.download.space %ld %ld", needed, free)
        }
    }
}

/// Descarga de archivos grandes con progreso, reanudación y destino final.
///
/// Si la conexión se corta, se reintenta automáticamente hasta 5 veces
/// reanudando desde donde iba (si el servidor lo permite).
public final class FileDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private var session: URLSession!
    private var continuation: CheckedContinuation<URL, Error>?
    private var destination: URL!
    private var progressHandler: ((DownloadProgress) -> Void)?
    private var task: URLSessionDownloadTask?
    private var lastSample: (date: Date, bytes: Int64) = (Date(), 0)
    private var speed: Double = 0
    private var cancelled = false
    private let lock = NSLock()

    public override init() {
        super.init()
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 60 * 60 * 12
        cfg.waitsForConnectivity = true
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }

    public func cancel() {
        lock.lock(); cancelled = true; lock.unlock()
        task?.cancel()
    }

    public func download(_ url: URL, to destination: URL, headers: [String: String] = [:],
                         progress: @escaping (DownloadProgress) -> Void) async throws -> URL {
        self.destination = destination
        self.progressHandler = progress
        // URLSession retiene a su delegado hasta que se invalida: se libera
        // al terminar para no dejar memoria retenida tras cada descarga.
        defer { session.finishTasksAndInvalidate() }
        var resumeData: Data?
        var attempts = 0
        while true {
            attempts += 1
            do {
                return try await withCheckedThrowingContinuation { cont in
                    self.continuation = cont
                    let t: URLSessionDownloadTask
                    if let resumeData {
                        t = session.downloadTask(withResumeData: resumeData)
                    } else {
                        var req = URLRequest(url: url)
                        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
                        t = session.downloadTask(with: req)
                    }
                    self.task = t
                    self.lastSample = (Date(), 0)
                    t.resume()
                }
            } catch {
                lock.lock(); let wasCancelled = cancelled; lock.unlock()
                if wasCancelled { throw DownloadError.cancelled }
                let ns = error as NSError
                resumeData = ns.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
                if attempts >= 5 || (error is DownloadError) { throw error }
                Log.warn("Descarga interrumpida (intento \(attempts)): \(error.localizedDescription)")
                try await Task.sleep(nanoseconds: UInt64(attempts) * 3_000_000_000)
            }
        }
    }

    // MARK: URLSessionDownloadDelegate

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                           didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                           totalBytesExpectedToWrite: Int64) {
        let now = Date()
        let dt = now.timeIntervalSince(lastSample.date)
        if dt >= 1 {
            let instant = Double(totalBytesWritten - lastSample.bytes) / dt
            speed = speed == 0 ? instant : speed * 0.7 + instant * 0.3
            lastSample = (now, totalBytesWritten)
            progressHandler?(DownloadProgress(bytesWritten: totalBytesWritten,
                                              totalBytes: totalBytesExpectedToWrite,
                                              bytesPerSecond: speed))
        }
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                           didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            continuation?.resume(throwing: DownloadError.http(http.statusCode))
            continuation = nil
            return
        }
        do {
            let fm = FileManager.default
            try? fm.removeItem(at: destination)
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: location, to: destination)
            continuation?.resume(returning: destination)
        } catch {
            continuation?.resume(throwing: error)
        }
        continuation = nil
    }

    /// Algunos servidores (por ejemplo, el de virtio-win en fedorapeople.org)
    /// redirigen a una dirección http://. macOS bloquea esas conexiones sin
    /// cifrar (App Transport Security), así que la redirección se pasa a https.
    public func urlSession(_ session: URLSession, task: URLSessionTask,
                           willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest,
                           completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(Self.secureRedirect(request))
    }

    /// Devuelve la petición con el esquema cambiado a https si era http.
    public static func secureRedirect(_ request: URLRequest) -> URLRequest {
        guard let url = request.url, url.scheme?.lowercased() == "http",
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return request }
        parts.scheme = "https"
        if parts.port == 80 { parts.port = nil }
        var secure = request
        secure.url = parts.url
        Log.info("Redirección http pasada a https: \(parts.host ?? "?")")
        return secure
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            continuation?.resume(throwing: error)
            continuation = nil
        }
    }
}

/// Suma SHA-256 de archivos grandes, leída por bloques.
public enum Checksum {
    public static func sha256(of url: URL, progress: ((Double) -> Void)? = nil) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let total = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        var hasher = SHA256()
        var done: Int64 = 0
        var lastReport = Date.distantPast
        while true {
            let chunk = try autoreleasepool { try handle.read(upToCount: 8 * 1024 * 1024) } ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
            done += Int64(chunk.count)
            if total > 0, Date().timeIntervalSince(lastReport) > 0.5 {
                progress?(Double(done) / Double(total))
                lastReport = Date()
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
