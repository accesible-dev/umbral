// SPDX-License-Identifier: MIT
import Foundation
import Network

/// Mensajes de estado que envían los guiones de Windows.
public enum GuestStatus: String, Sendable, CaseIterable {
    case driversInstalled = "drivers-installed"
    case nvdaDownloading = "nvda-downloading"
    case nvdaInstalling = "nvda-installing"
    case nvdaReady = "nvda-ready"
    case nvdaFailed = "nvda-failed"
    case nvdaBadSignature = "nvda-bad-signature"
    case ready = "ready"
    case agentStarted = "agent-started"
    case partitionExtended = "partition-extended"
    case partitionNoChange = "partition-nochange"
    case partitionFailed = "partition-failed"
    case sendFailed = "send-failed"
    case timeSynced = "time-synced"
    case noLink = "no-link"
    case runFailed = "run-failed"

    public var announcement: String { L10n.tr("guest.\(rawValue)") }
}

/// Petición HTTP mínima.
public struct MiniHTTPRequest: Equatable, Sendable {
    public var method: String
    public var path: String
    public var query: [String: String]
    public var headers: [String: String]
    public var body: Data

    /// Analiza una petición completa. Devuelve `nil` si aún faltan datos.
    /// Lanza error si la petición es inválida o demasiado grande.
    public static func parse(_ data: Data, maxBody: Int = 4 * 1024 * 1024) throws -> MiniHTTPRequest? {
        let separator = Data("\r\n\r\n".utf8)
        guard let headEnd = data.range(of: separator) else {
            if data.count > 16 * 1024 { throw ParseError.tooLarge }
            return nil
        }
        let head = String(decoding: data[data.startIndex..<headEnd.lowerBound], as: UTF8.self)
        var lines = head.components(separatedBy: "\r\n")
        guard !lines.isEmpty else { throw ParseError.malformed }
        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count >= 2 else { throw ParseError.malformed }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[name] = value
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        if length < 0 || length > maxBody { throw ParseError.tooLarge }
        let bodyStart = headEnd.upperBound
        guard data.count - (bodyStart - data.startIndex) >= length else { return nil }
        let body = data.subdata(in: bodyStart..<(bodyStart + length))

        let target = String(requestLine[1])
        var path = target
        var query: [String: String] = [:]
        if let q = target.firstIndex(of: "?") {
            path = String(target[..<q])
            for pair in target[target.index(after: q)...].split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
                let key = kv[0].removingPercentEncoding ?? kv[0]
                query[key] = kv.count > 1 ? (kv[1].removingPercentEncoding ?? kv[1]) : ""
            }
        }
        return MiniHTTPRequest(method: String(requestLine[0]).uppercased(), path: path,
                               query: query, headers: headers, body: body)
    }

    public enum ParseError: Error { case malformed, tooLarge }

    /// Analiza solo la cabecera. Devuelve la petición sin cuerpo y cuántos
    /// bytes ocupa la cabecera, o `nil` si aún no ha llegado entera.
    public static func parseHead(_ data: Data) throws -> (request: MiniHTTPRequest, headLength: Int, contentLength: Int)? {
        let separator = Data("\r\n\r\n".utf8)
        guard let headEnd = data.range(of: separator) else {
            if data.count > 16 * 1024 { throw ParseError.tooLarge }
            return nil
        }
        let headOnly = data.subdata(in: data.startIndex..<headEnd.upperBound)
        var withoutLength = String(decoding: headOnly, as: UTF8.self)
        // Se analiza como si no tuviera cuerpo para reutilizar `parse`.
        let lengthLine = withoutLength.components(separatedBy: "\r\n").first { $0.lowercased().hasPrefix("content-length:") }
        var contentLength = 0
        if let line = lengthLine {
            let value = line.components(separatedBy: ":").dropFirst().joined(separator: ":")
            contentLength = Int(value.trimmingCharacters(in: .whitespaces)) ?? -1
            withoutLength = withoutLength.replacingOccurrences(of: line + "\r\n", with: "")
        }
        guard contentLength >= 0, var req = try parse(Data(withoutLength.utf8)) else { throw ParseError.malformed }
        req.headers["content-length"] = String(contentLength)
        return (req, headEnd.upperBound - data.startIndex, contentLength)
    }
}

/// Qué hacer con un archivo que llega de Windows.
public enum IncomingAction: String, Sendable {
    /// Guardarlo en Descargas.
    case save
    /// Guardarlo y abrirlo con la aplicación del Mac que corresponda.
    case open
    /// Imprimirlo en la impresora predeterminada del Mac.
    case print
    /// Imagen copiada en Windows: va al portapapeles del Mac.
    case clipboard
}

/// Aplicación de Windows (menú Inicio) que se puede abrir desde el Mac.
public struct WindowsApp: Identifiable, Hashable, Sendable, Decodable {
    public var id: String { appID }
    public let name: String
    public let appID: String

    enum CodingKeys: String, CodingKey { case name = "Name", appID = "AppID" }

    public init(name: String, appID: String) { self.name = name; self.appID = appID }

    /// Lista enviada por el agente (JSON de Get-StartApps; un solo objeto o una lista).
    public static func parseList(_ data: Data) -> [WindowsApp] {
        let decoder = JSONDecoder()
        var apps = (try? decoder.decode([WindowsApp].self, from: data))
            ?? ((try? decoder.decode(WindowsApp.self, from: data)).map { [$0] } ?? [])
        apps = apps.filter { !$0.name.isEmpty && !$0.appID.isEmpty }
        var seen = Set<String>()
        apps = apps.filter { seen.insert($0.appID).inserted }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// Archivo del Mac que espera a que Windows lo descargue.
public struct OutgoingFile: Sendable, Equatable {
    public let id: String
    public let url: URL
    public let name: String
    public let size: Int64
    /// Archivo temporal (p. ej. una carpeta comprimida) que se borra al terminar.
    public let isTemporary: Bool
    /// Abrirlo en Windows al recibirlo (por ejemplo, un instalador).
    public let runAfterReceiving: Bool

    public init(url: URL, name: String, size: Int64, isTemporary: Bool, runAfterReceiving: Bool = false) {
        self.id = UUID().uuidString.lowercased()
        self.url = url
        self.name = name
        self.size = size
        self.isTemporary = isTemporary
        self.runAfterReceiving = runAfterReceiving
    }
}

/// Servidor HTTP local que solo escucha en 127.0.0.1. Dentro de Windows,
/// la red NAT de QEMU hace que la dirección 10.0.2.2 llegue a este puerto.
/// Todas las peticiones deben incluir la cabecera `X-Umbral-Token`.
///
/// Rutas:
/// - `POST /status` — cuerpo: un `GuestStatus`
/// - `POST /clipboard` — cuerpo: texto en base64 (Windows → Mac)
/// - `GET /poll?seq=N` — respuesta JSON `{seq, clip, command, files, agentVersion}` (Mac → Windows)
/// - `GET /file?id=X` — descarga un archivo enviado desde el Mac
/// - `POST /file-received` — cuerpo: id del archivo ya guardado en Windows
/// - `POST /upload?name=B64&action=save|open|print` — archivo de Windows al Mac (cuerpo en bruto)
/// - `POST /apps` — lista de aplicaciones de Windows (JSON en base64)
/// - `POST /open-url` — enlace de Windows para abrir en el Mac (http, https, mailto)
/// - `GET /clipboard-image` — imagen PNG del portapapeles del Mac
/// - `GET /agent` — versión actual del agente (para que se actualice solo)
public final class GuestBridgeServer: @unchecked Sendable {
    public private(set) var port: UInt16
    private let token: String
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "org.umbral.bridge")
    private let lock = NSLock()

    private var clipSeq = 0
    private var clipText: String?
    private var imageSeq = 0
    private var imageData: Data?
    private var pendingCommands: [String] = []
    private var outgoing: [OutgoingFile] = []
    public private(set) var lastContact: Date?

    /// Versión del agente que Umbral espera y su guion (codificado para Windows).
    public var agentVersion = 0
    public var agentScript: Data?
    /// Carpeta donde se guardan los archivos que llegan de Windows.
    public var incomingDirectory: URL = FileManager.default.temporaryDirectory
    /// Tamaño máximo de un archivo que llega de Windows (por defecto 32 GB).
    public var maxUploadBytes: Int64 = 32 * 1024 * 1024 * 1024

    public var onStatus: ((GuestStatus) -> Void)?
    public var onClipboard: ((String) -> Void)?
    public var onFirstContact: (() -> Void)?
    /// Windows terminó de guardar un archivo enviado desde el Mac.
    public var onFileDelivered: ((OutgoingFile) -> Void)?
    /// Llegó un archivo de Windows (ruta temporal, nombre original, qué hacer).
    public var onFileReceived: ((URL, String, IncomingAction) -> Void)?
    /// Windows pide abrir un enlace en el Mac.
    public var onOpenURL: ((URL) -> Void)?
    /// Llegó la lista de aplicaciones de Windows.
    public var onApps: (([WindowsApp]) -> Void)?

    public init(port: UInt16, token: String) {
        self.port = port
        self.token = token
    }

    /// Elige un puerto libre en 127.0.0.1 (entre 47000 y 47999).
    public static func choosePort() -> UInt16 {
        for _ in 0..<50 {
            let candidate = UInt16.random(in: 47000...47999)
            if isPortFree(candidate) { return candidate }
        }
        return 47123
    }

    static func isPortFree(_ port: UInt16) -> Bool {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        guard s >= 0 else { return false }
        defer { close(s) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return rc == 0
    }

    public func start() throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        let l = try NWListener(using: params)
        l.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
        l.stateUpdateHandler = { state in
            if case let .failed(err) = state { Log.error("Puente con Windows: \(err)") }
        }
        l.start(queue: queue)
        listener = l
        Log.info("Puente con Windows escuchando en 127.0.0.1:\(port)")
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }

    /// Texto del Mac que Windows recogerá en su siguiente consulta.
    public func publishClipboard(_ text: String) {
        lock.lock(); clipSeq += 1; clipText = text; lock.unlock()
    }

    /// Imagen (PNG) del portapapeles del Mac que Windows recogerá.
    public func publishImage(_ png: Data) {
        lock.lock(); imageSeq += 1; imageData = png; lock.unlock()
    }

    /// Enlace que Windows pide abrir: solo web y correo.
    public static func safeURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 8192, let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else { return nil }
        if scheme != "mailto" && (url.host ?? "").isEmpty { return nil }
        return url
    }

    /// Pone archivos en la cola para que Windows los descargue.
    public func enqueue(files: [OutgoingFile]) {
        lock.lock(); outgoing.append(contentsOf: files); lock.unlock()
    }

    public var pendingFileCount: Int {
        lock.lock(); defer { lock.unlock() }
        return outgoing.count
    }

    /// Orden que el agente ejecutará en su siguiente consulta.
    public func enqueue(command: String) {
        lock.lock()
        // Una misma orden pendiente no se repite.
        if !pendingCommands.contains(command) { pendingCommands.append(command) }
        lock.unlock()
    }

    private func accept(_ conn: NWConnection) {
        let state = ConnectionState()
        conn.start(queue: queue)
        receive(conn, buffer: Data(), state: state)
        watchdog(conn, state: state)
    }

    /// Estado de una conexión: actividad (para cerrar las que se cuelgan) y
    /// subida en curso.
    private final class ConnectionState {
        var lastActivity = Date()
        var closed = false
        var upload: (handle: FileHandle, url: URL, name: String, action: IncomingAction, remaining: Int64)?
    }

    /// Cierra la conexión si pasa 30 segundos sin actividad.
    private func watchdog(_ conn: NWConnection, state: ConnectionState) {
        queue.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard !state.closed else { return }
            if Date().timeIntervalSince(state.lastActivity) > 30 {
                self?.abortUpload(state)
                state.closed = true
                conn.cancel()
            } else {
                self?.watchdog(conn, state: state)
            }
        }
    }

    private func closeConnection(_ conn: NWConnection, _ state: ConnectionState) {
        state.closed = true
        conn.cancel()
    }

    private func receive(_ conn: NWConnection, buffer: Data, state: ConnectionState) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self else { conn.cancel(); return }
            state.lastActivity = Date()
            if state.upload != nil {
                if let data, !data.isEmpty { self.writeUpload(data, conn: conn, state: state) }
                if state.upload != nil {
                    if isComplete || error != nil { self.abortUpload(state); self.closeConnection(conn, state); return }
                    self.receive(conn, buffer: Data(), state: state)
                }
                return
            }
            var buf = buffer
            if let data { buf.append(data) }
            do {
                if let head = try MiniHTTPRequest.parseHead(buf), head.request.method == "POST", head.request.path == "/upload" {
                    self.beginUpload(head.request, contentLength: head.contentLength,
                                     initial: buf.subdata(in: (buf.startIndex + head.headLength)..<buf.endIndex),
                                     conn: conn, state: state)
                    return
                }
                if let req = try MiniHTTPRequest.parse(buf) {
                    if req.method == "GET", req.path == "/file" {
                        self.serveFile(req, conn: conn, state: state)
                        return
                    }
                    let (status, body) = self.handle(req)
                    self.respond(conn, status: status, body: body)
                    return
                }
            } catch {
                self.respond(conn, status: 400, body: Data("bad request".utf8))
                return
            }
            if isComplete || error != nil { self.closeConnection(conn, state); return }
            self.receive(conn, buffer: buf, state: state)
        }
    }

    private func authorized(_ req: MiniHTTPRequest) -> Bool {
        Self.constantTimeEquals(req.headers["x-umbral-token"] ?? "", token)
    }

    // MARK: Archivos de Windows al Mac

    private func beginUpload(_ req: MiniHTTPRequest, contentLength: Int, initial: Data, conn: NWConnection, state: ConnectionState) {
        guard authorized(req) else { respond(conn, status: 403, body: Data("forbidden".utf8)); return }
        guard Int64(contentLength) <= maxUploadBytes,
              let b64 = req.query["name"], let nameData = Data(base64Encoded: b64),
              let name = Self.safeFileName(String(decoding: nameData, as: UTF8.self)) else {
            respond(conn, status: 400, body: Data("bad request".utf8)); return
        }
        let dir = incomingDirectory.appendingPathComponent(".umbral-recibiendo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = dir.appendingPathComponent(UUID().uuidString)
        guard FileManager.default.createFile(atPath: tmp.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: tmp) else {
            respond(conn, status: 400, body: Data("cannot write".utf8)); return
        }
        var action = IncomingAction(rawValue: req.query["action"] ?? "") ?? .save
        if req.query["open"] == "1" { action = .open }
        state.upload = (handle, tmp, name, action, Int64(contentLength))
        if !initial.isEmpty { writeUpload(initial, conn: conn, state: state) }
        if state.upload != nil { receive(conn, buffer: Data(), state: state) }
    }

    private func writeUpload(_ data: Data, conn: NWConnection, state: ConnectionState) {
        guard var up = state.upload else { return }
        let chunk = data.prefix(Int(min(Int64(data.count), up.remaining)))
        do { try up.handle.write(contentsOf: chunk) } catch {
            abortUpload(state)
            respond(conn, status: 400, body: Data("write failed".utf8))
            return
        }
        up.remaining -= Int64(chunk.count)
        state.upload = up
        if up.remaining <= 0 {
            try? up.handle.close()
            state.upload = nil
            onFileReceived?(up.url, up.name, up.action)
            respond(conn, status: 200, body: Data("ok".utf8))
        }
    }

    private func abortUpload(_ state: ConnectionState) {
        guard let up = state.upload else { return }
        try? up.handle.close()
        try? FileManager.default.removeItem(at: up.url)
        state.upload = nil
    }

    /// Nombre de archivo seguro: sin rutas, sin caracteres de control y no vacío.
    public static func safeFileName(_ raw: String) -> String? {
        var name = raw.components(separatedBy: CharacterSet(charactersIn: "/\\:")).last ?? ""
        name = String(String.UnicodeScalarView(name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix(".") { name.removeFirst() }
        if name.isEmpty || name.count > 255 { return nil }
        return name
    }

    // MARK: Archivos del Mac a Windows

    private func serveFile(_ req: MiniHTTPRequest, conn: NWConnection, state: ConnectionState) {
        guard authorized(req) else { respond(conn, status: 403, body: Data("forbidden".utf8)); return }
        lock.lock()
        let file = outgoing.first { $0.id == req.query["id"] }
        lock.unlock()
        guard let file, let handle = try? FileHandle(forReadingFrom: file.url) else {
            respond(conn, status: 404, body: Data("not found".utf8)); return
        }
        var head = "HTTP/1.1 200 OK\r\n"
        head += "Content-Type: application/octet-stream\r\n"
        head += "Content-Length: \(file.size)\r\n"
        head += "Connection: close\r\n\r\n"
        conn.send(content: Data(head.utf8), completion: .contentProcessed { [weak self] error in
            guard error == nil else { try? handle.close(); self?.closeConnection(conn, state); return }
            self?.sendChunks(handle, conn: conn, state: state)
        })
    }

    private func sendChunks(_ handle: FileHandle, conn: NWConnection, state: ConnectionState) {
        let chunk = (try? handle.read(upToCount: 1 << 20)) ?? Data()
        if chunk.isEmpty {
            try? handle.close()
            conn.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
                self?.closeConnection(conn, state)
            })
            return
        }
        conn.send(content: chunk, completion: .contentProcessed { [weak self] error in
            state.lastActivity = Date()
            guard error == nil else { try? handle.close(); self?.closeConnection(conn, state); return }
            self?.sendChunks(handle, conn: conn, state: state)
        })
    }

    /// Lógica de las rutas (separada para poder probarla).
    public func handle(_ req: MiniHTTPRequest) -> (Int, Data) {
        guard Self.constantTimeEquals(req.headers["x-umbral-token"] ?? "", token) else {
            return (403, Data("forbidden".utf8))
        }
        lock.lock()
        let first = lastContact == nil
        lastContact = Date()
        lock.unlock()
        if first { onFirstContact?() }

        switch (req.method, req.path) {
        case ("POST", "/status"):
            let text = String(decoding: req.body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if let status = GuestStatus(rawValue: text) { onStatus?(status) }
            return (200, Data("ok".utf8))
        case ("POST", "/clipboard"):
            let b64 = String(decoding: req.body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if let data = Data(base64Encoded: b64) {
                onClipboard?(String(decoding: data, as: UTF8.self))
            }
            return (200, Data("ok".utf8))
        case ("POST", "/file-received"):
            let id = String(decoding: req.body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            lock.lock()
            let file = outgoing.first { $0.id == id }
            outgoing.removeAll { $0.id == id }
            lock.unlock()
            if let file {
                if file.isTemporary { try? FileManager.default.removeItem(at: file.url) }
                onFileDelivered?(file)
            }
            return (200, Data("ok".utf8))
        case ("POST", "/open-url"):
            if let url = Self.safeURL(String(decoding: req.body, as: UTF8.self)) {
                onOpenURL?(url)
                return (200, Data("ok".utf8))
            }
            return (400, Data("bad url".utf8))
        case ("GET", "/clipboard-image"):
            lock.lock(); let png = imageData; lock.unlock()
            guard let png else { return (404, Data("not found".utf8)) }
            return (200, png)
        case ("POST", "/apps"):
            let b64 = String(decoding: req.body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if let data = Data(base64Encoded: b64) { onApps?(WindowsApp.parseList(data)) }
            return (200, Data("ok".utf8))
        case ("GET", "/agent"):
            guard let script = agentScript else { return (404, Data("not found".utf8)) }
            return (200, script)
        case ("GET", "/poll"):
            lock.lock()
            var obj: [String: Any] = ["seq": clipSeq]
            let clientSeq = Int(req.query["seq"] ?? "-1") ?? -1
            if clientSeq >= 0, clientSeq < clipSeq, let text = clipText {
                obj["clip"] = Data(text.utf8).base64EncodedString()
            }
            if !outgoing.isEmpty {
                obj["files"] = outgoing.map { f -> [String: Any] in
                    ["id": f.id, "name": Data(f.name.utf8).base64EncodedString(), "size": f.size,
                     "run": f.runAfterReceiving]
                }
            }
            obj["agentVersion"] = agentVersion
            obj["imageSeq"] = imageSeq
            if !pendingCommands.isEmpty {
                obj["command"] = pendingCommands.removeFirst()
            }
            lock.unlock()
            let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8)
            return (200, data)
        default:
            return (404, Data("not found".utf8))
        }
    }

    private func respond(_ conn: NWConnection, status: Int, body: Data) {
        let reason: String
        switch status {
        case 200: reason = "OK"
        case 400: reason = "Bad Request"
        case 403: reason = "Forbidden"
        default: reason = "Not Found"
        }
        let contentType: String
        if body.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            contentType = "image/png"
        } else if body.first == UInt8(ascii: "{") {
            contentType = "application/json; charset=utf-8"
        } else {
            contentType = "text/plain; charset=utf-8"
        }
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Connection: close\r\n\r\n"
        var out = Data(head.utf8)
        out.append(body)
        conn.send(content: out, completion: .contentProcessed { _ in conn.cancel() })
    }

    static func constantTimeEquals(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<x.count { diff |= x[i] ^ y[i] }
        return diff == 0
    }
}
