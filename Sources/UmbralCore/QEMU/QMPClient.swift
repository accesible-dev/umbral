// SPDX-License-Identifier: MIT
import Foundation

public enum QMPError: LocalizedError {
    case connectFailed(String)
    case notConnected
    case commandFailed(String, String)
    case timeout(String)
    case invalidResponse
    case processExited

    public var errorDescription: String? {
        switch self {
        case let .connectFailed(reason): return L10n.tr("error.qmp.connect %@", reason)
        case .notConnected: return L10n.tr("error.qmp.notConnected")
        case let .commandFailed(cmd, desc): return L10n.tr("error.qmp.command %@ %@", cmd, desc)
        case let .timeout(cmd): return L10n.tr("error.qmp.timeout %@", cmd)
        case .invalidResponse: return L10n.tr("error.qmp.invalid")
        case .processExited: return L10n.tr("error.qmp.exited")
        }
    }
}

/// Cliente del protocolo QMP de QEMU sobre un socket Unix.
///
/// Las respuestas JSON llegan por líneas. Cada orden lleva un `id`
/// para emparejar la respuesta; los eventos (`RESET`, `SHUTDOWN`,
/// `STOP`, `RESUME`, `DEVICE_DELETED`...) se entregan a `onEvent`.
public final class QMPClient: @unchecked Sendable {
    public typealias JSON = [String: Any]

    private var fd: Int32 = -1
    private let lock = NSLock()
    private var nextID = 1
    private var pending: [Int: (Result<Any, Error>) -> Void] = [:]
    private var buffer = Data()
    private var readerThread: Thread?

    /// Se llama en una cola secundaria.
    public var onEvent: ((String, JSON) -> Void)?
    /// Se llama una vez cuando el socket se cierra.
    public var onDisconnect: (() -> Void)?

    public init() {}

    deinit { close() }

    public var isConnected: Bool {
        lock.lock(); defer { lock.unlock() }
        return fd >= 0
    }

    /// Conecta reintentando hasta `timeout` segundos (QEMU tarda un poco
    /// en crear el socket) y negocia las capacidades.
    /// - Parameter isAlive: si devuelve falso (QEMU ya terminó), se deja de
    ///   esperar enseguida en vez de agotar el tiempo.
    public func connect(path: String, timeout: TimeInterval = 15,
                        isAlive: @escaping () -> Bool = { true }) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        var lastError = "?"
        while Date() < deadline {
            if !isAlive() { throw QMPError.processExited }
            if let sock = Self.openSocket(path: path, error: &lastError) {
                lock.lock(); fd = sock; lock.unlock()
                startReader()
                // Saludo de QEMU y negociación
                _ = try await execute("qmp_capabilities", timeout: 10)
                return
            }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        throw QMPError.connectFailed(lastError)
    }

    private static func openSocket(path: String, error: inout String) -> Int32? {
        let sock = socket(AF_UNIX, SOCK_STREAM, 0)
        guard sock >= 0 else { error = String(cString: strerror(errno)); return nil }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        let bytes = Array(path.utf8CString)
        guard bytes.count <= maxLen else {
            Darwin.close(sock)
            error = "path too long"
            return nil
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            bytes.withUnsafeBytes { src in
                raw.copyMemory(from: UnsafeRawBufferPointer(rebasing: src[0..<bytes.count]))
            }
        }
        let len = socklen_t(MemoryLayout<sockaddr_un>.size)
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(sock, $0, len) }
        }
        if rc != 0 {
            error = String(cString: strerror(errno))
            Darwin.close(sock)
            return nil
        }
        var one: Int32 = 1
        setsockopt(sock, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        return sock
    }

    private func startReader() {
        let thread = Thread { [weak self] in self?.readLoop() }
        thread.name = "org.umbral.qmp"
        readerThread = thread
        thread.start()
    }

    private func readLoop() {
        var chunk = [UInt8](repeating: 0, count: 65536)
        while true {
            lock.lock(); let sock = fd; lock.unlock()
            if sock < 0 { break }
            let n = read(sock, &chunk, chunk.count)
            if n <= 0 { break }
            buffer.append(chunk, count: n)
            while let nl = buffer.firstIndex(of: 0x0A) {
                let line = buffer.subdata(in: buffer.startIndex..<nl)
                buffer.removeSubrange(buffer.startIndex...nl)
                handleLine(line)
            }
        }
        handleDisconnect()
    }

    private func handleLine(_ line: Data) {
        guard !line.isEmpty,
              let obj = try? JSONSerialization.jsonObject(with: line) as? JSON else { return }
        if let event = obj["event"] as? String {
            onEvent?(event, (obj["data"] as? JSON) ?? [:])
            return
        }
        if obj["QMP"] != nil { return } // saludo
        guard let id = obj["id"] as? Int else { return }
        lock.lock(); let cb = pending.removeValue(forKey: id); lock.unlock()
        if let err = obj["error"] as? JSON {
            let desc = (err["desc"] as? String) ?? "?"
            cb?(.failure(QMPError.commandFailed("#\(id)", desc)))
        } else {
            cb?(.success(obj["return"] ?? ([:] as JSON)))
        }
    }

    private func handleDisconnect() {
        lock.lock()
        let wasOpen = fd >= 0
        if fd >= 0 { Darwin.close(fd); fd = -1 }
        let callbacks = pending
        pending.removeAll()
        lock.unlock()
        for (_, cb) in callbacks { cb(.failure(QMPError.notConnected)) }
        if wasOpen { onDisconnect?() }
    }

    public func close() {
        lock.lock()
        let sock = fd
        lock.unlock()
        if sock >= 0 { shutdown(sock, SHUT_RDWR) }
    }

    /// Ejecuta una orden QMP y devuelve el campo `return`.
    @discardableResult
    public func execute(_ command: String, arguments: JSON? = nil, timeout: TimeInterval = 20) async throws -> Any {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Any, Error>) in
            lock.lock()
            guard fd >= 0 else {
                lock.unlock()
                cont.resume(throwing: QMPError.notConnected)
                return
            }
            let id = nextID
            nextID += 1
            var finished = false
            let finishLock = NSLock()
            let finish: (Result<Any, Error>) -> Void = { result in
                finishLock.lock()
                if finished { finishLock.unlock(); return }
                finished = true
                finishLock.unlock()
                cont.resume(with: result)
            }
            pending[id] = finish
            var msg: JSON = ["execute": command, "id": id]
            if let arguments { msg["arguments"] = arguments }
            let sock = fd
            lock.unlock()

            guard var data = try? JSONSerialization.data(withJSONObject: msg) else {
                lock.lock(); pending.removeValue(forKey: id); lock.unlock()
                finish(.failure(QMPError.invalidResponse))
                return
            }
            data.append(0x0A)
            let ok = data.withUnsafeBytes { raw -> Bool in
                var offset = 0
                while offset < raw.count {
                    let w = write(sock, raw.baseAddress!.advanced(by: offset), raw.count - offset)
                    if w <= 0 { return false }
                    offset += w
                }
                return true
            }
            if !ok {
                lock.lock(); pending.removeValue(forKey: id); lock.unlock()
                finish(.failure(QMPError.notConnected))
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                guard let self else { return }
                self.lock.lock(); let cb = self.pending.removeValue(forKey: id); self.lock.unlock()
                cb?(.failure(QMPError.timeout(command)))
            }
        }
    }

    // MARK: Órdenes de alto nivel

    public func pause() async throws { try await execute("stop") }
    public func resume() async throws { try await execute("cont") }
    public func systemPowerdown() async throws { try await execute("system_powerdown") }
    public func systemReset() async throws { try await execute("system_reset") }
    public func quit() async throws { try await execute("quit", timeout: 5) }

    /// Estado de ejecución: "running", "paused", "shutdown"...
    public func queryStatus() async throws -> String {
        let r = try await execute("query-status")
        return ((r as? JSON)?["status"] as? String) ?? "unknown"
    }

    /// Envía una combinación (p. ej. ["ctrl", "alt", "delete"]).
    public func sendKeys(_ qcodes: [String], holdMs: Int = 80) async throws {
        let keys = qcodes.map { ["type": "qcode", "data": $0] as JSON }
        try await execute("send-key", arguments: ["keys": keys, "hold-time": holdMs])
    }

    /// Pulsación o liberación de una tecla con su código QEMU.
    public func keyEvent(qcode: String, down: Bool) async throws {
        let key: JSON = ["type": "qcode", "data": qcode]
        let data: JSON = ["down": down, "key": key]
        let event: JSON = ["type": "key", "data": data]
        try await execute("input-send-event", arguments: ["events": [event]])
    }

    /// Movimiento absoluto del ratón (0–32767 en cada eje) y clic opcional.
    public func absoluteClick(x: Int, y: Int, button: String = "left") async throws {
        let xData: JSON = ["axis": "x", "value": x]
        let yData: JSON = ["axis": "y", "value": y]
        let move: [JSON] = [["type": "abs", "data": xData], ["type": "abs", "data": yData]]
        try await execute("input-send-event", arguments: ["events": move])
        for down in [true, false] {
            let btnData: JSON = ["down": down, "button": button]
            let event: JSON = ["type": "btn", "data": btnData]
            try await execute("input-send-event", arguments: ["events": [event]])
        }
    }

    /// Guarda la pantalla actual como PNG (QEMU 7.1 o posterior).
    /// Captura de pantalla. Por defecto en PPM: QEMU no la comprime, así que
    /// Windows apenas se detiene (en PNG la pausa cortaba el sonido).
    public func screendump(to url: URL, format: String = "ppm") async throws {
        try await execute("screendump", arguments: ["filename": url.path, "format": format], timeout: 10)
    }

    /// Conecta en caliente un archivo de imagen como memoria USB.
    public func attachUSBDisk(id: String, imagePath: String, readOnly: Bool) async throws {
        try await execute("blockdev-add", arguments: [
            "node-name": "\(id)-node",
            "driver": "raw",
            "read-only": readOnly,
            "file": ["driver": "file", "filename": imagePath, "read-only": readOnly] as JSON
        ])
        try await execute("device_add", arguments: [
            "driver": "usb-storage",
            "id": id,
            "drive": "\(id)-node",
            "bus": "xhci.0",
            "removable": true
        ])
    }

    /// Desconecta una memoria USB conectada con `attachUSBDisk`.
    /// La retirada del dispositivo es asíncrona: se espera al evento
    /// `DEVICE_DELETED` antes de liberar el archivo.
    public func detachUSBDisk(id: String, waitSeconds: Double = 10) async throws {
        try await execute("device_del", arguments: ["id": id])
        let deadline = Date().addingTimeInterval(waitSeconds)
        while Date() < deadline {
            let r = try await execute("qom-list", arguments: ["path": "/machine/peripheral"])
            let names = (r as? [JSON])?.compactMap { $0["name"] as? String } ?? []
            if !names.contains(id) { break }
            try await Task.sleep(nanoseconds: 300_000_000)
        }
        // El disco SCSI interno de usb-storage puede tardar algo más en
        // soltar la imagen: se reintenta mientras QEMU diga que sigue en uso.
        var lastError: Error?
        for _ in 0..<Int(waitSeconds * 4) {
            do {
                try await execute("blockdev-del", arguments: ["node-name": "\(id)-node"])
                return
            } catch {
                lastError = error
                try await Task.sleep(nanoseconds: 250_000_000)
            }
        }
        if let lastError { throw lastError }
    }

    /// Conecta un dispositivo USB físico del Mac (experimental).
    public func attachUSBHost(id: String, vendorID: Int, productID: Int) async throws {
        try await execute("device_add", arguments: [
            "driver": "usb-host", "id": id, "bus": "xhci.0",
            "vendorid": vendorID, "productid": productID
        ])
    }

    public func detachDevice(id: String) async throws {
        try await execute("device_del", arguments: ["id": id])
    }
}
