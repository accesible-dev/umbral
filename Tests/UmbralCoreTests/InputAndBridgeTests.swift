// SPDX-License-Identifier: MIT
import XCTest
@testable import UmbralCore

final class KeyboardTests: XCTestCase {
    func testKeyMapping() {
        XCTAssertEqual(KeyMapper.qcode(for: 0x00), "a")
        XCTAssertEqual(KeyMapper.qcode(for: 0x24), "ret")
        XCTAssertEqual(KeyMapper.qcode(for: 0x37), "meta_l")
        XCTAssertEqual(KeyMapper.qcode(for: 0x37, commandAsWindows: false), "alt")
        XCTAssertEqual(KeyMapper.qcode(for: 0x3A, commandAsWindows: false), "meta_l")
        XCTAssertEqual(KeyMapper.qcode(for: 0x72), "insert")
        XCTAssertEqual(KeyMapper.qcode(for: 0x75), "delete")
        XCTAssertNil(KeyMapper.qcode(for: 0xFF))
        // Sin códigos duplicados para teclas distintas (salvo las de PC/JIS).
        let values = KeyMapper.table.values
        XCTAssertEqual(Set(values).count, values.count)
    }

    func testChords() {
        XCTAssertTrue(KeyChord.defaultRelease.isSafeAsGlobalShortcut)
        XCTAssertTrue(KeyChord.defaultCapture.isSafeAsGlobalShortcut)
        XCTAssertFalse(KeyChord(keyCode: 0x0E, modifiers: [.control, .option]).isSafeAsGlobalShortcut)
        XCTAssertFalse(KeyChord(keyCode: 0x0E, modifiers: [.command]).isSafeAsGlobalShortcut)
        XCTAssertFalse(KeyChord.defaultRelease.spokenName.isEmpty)
    }

    func testSpanishTyping() {
        let plan = TextTyper.plan("Hola, ¿qué tal? ñ @", layout: .spanish)
        XCTAssertEqual(plan.unsupported, 0)
        XCTAssertEqual(plan.strokes.first, TextTyper.Stroke(keys: ["shift", "h"]))
        XCTAssertTrue(plan.strokes.contains(TextTyper.Stroke(keys: ["semicolon"])))           // ñ
        XCTAssertTrue(plan.strokes.contains(TextTyper.Stroke(keys: ["alt_r", "2"])))          // @
        XCTAssertTrue(plan.strokes.contains(TextTyper.Stroke(keys: ["shift", "equal"])))      // ¿
        // é = tecla muerta ´ + e
        let e = TextTyper.strokes(for: "é", layout: .spanish)!
        XCTAssertEqual(e.map(\.keys), [["apostrophe"], ["e"]])
    }

    func testUSTypingAndUnsupported() {
        let plan = TextTyper.plan("a@b 😀", layout: .us)
        XCTAssertEqual(plan.unsupported, 1)
        XCTAssertTrue(plan.strokes.contains(TextTyper.Stroke(keys: ["shift", "2"])))
    }

    func testHidutilParsing() {
        let out = """
        (
                {
                HIDKeyboardModifierMappingDst = 30064771300;
                HIDKeyboardModifierMappingSrc = 30064771129;
            },
                {
                HIDKeyboardModifierMappingDst = 30064771142;
                HIDKeyboardModifierMappingSrc = 30064771143;
            }
        )
        """
        let entries = KeyboardRemapper.parseExisting(out)
        XCTAssertEqual(entries.count, 2)
        let json = KeyboardRemapper.mappingJSON(preserving: entries)
        // La reasignación previa de Bloq Mayús se sustituye; la otra se conserva.
        XCTAssertTrue(json.contains("30064771143"))
        XCTAssertFalse(json.contains("30064771300"))
        XCTAssertTrue(json.contains("\(KeyboardRemapper.insertUsage)"))
        XCTAssertTrue(KeyboardRemapper.parseExisting("(null)").isEmpty)
    }
}

final class BridgeTests: XCTestCase {
    func testHTTPParsing() throws {
        let raw = "POST /status?x=1&y=%20z HTTP/1.1\r\nHost: 10.0.2.2\r\nX-Umbral-Token: abc\r\nContent-Length: 5\r\n\r\nready"
        let req = try XCTUnwrap(MiniHTTPRequest.parse(Data(raw.utf8)))
        XCTAssertEqual(req.method, "POST")
        XCTAssertEqual(req.path, "/status")
        XCTAssertEqual(req.query["y"], " z")
        XCTAssertEqual(req.headers["x-umbral-token"], "abc")
        XCTAssertEqual(String(decoding: req.body, as: UTF8.self), "ready")

        // Petición incompleta: aún no se puede analizar.
        XCTAssertNil(try MiniHTTPRequest.parse(Data("GET / HTTP/1.1\r\nHost".utf8)))
        let partialBody = "POST /c HTTP/1.1\r\nContent-Length: 10\r\n\r\nabc"
        XCTAssertNil(try MiniHTTPRequest.parse(Data(partialBody.utf8)))
        // Demasiado grande.
        let huge = "POST /c HTTP/1.1\r\nContent-Length: 999999999\r\n\r\n"
        XCTAssertThrowsError(try MiniHTTPRequest.parse(Data(huge.utf8)))
    }

    private func request(_ method: String, _ path: String, token: String = "t0k3n", body: String = "", query: [String: String] = [:]) -> MiniHTTPRequest {
        MiniHTTPRequest(method: method, path: path, query: query,
                        headers: ["x-umbral-token": token], body: Data(body.utf8))
    }

    func testTokenRequired() {
        let server = GuestBridgeServer(port: 47001, token: "t0k3n")
        XCTAssertEqual(server.handle(request("GET", "/poll", token: "malo")).0, 403)
        XCTAssertEqual(server.handle(request("GET", "/nada")).0, 404)
    }

    func testStatusClipboardAndPoll() throws {
        let server = GuestBridgeServer(port: 47002, token: "t0k3n")
        var statuses: [GuestStatus] = []
        var clips: [String] = []
        server.onStatus = { statuses.append($0) }
        server.onClipboard = { clips.append($0) }

        XCTAssertEqual(server.handle(request("POST", "/status", body: "ready\n")).0, 200)
        XCTAssertEqual(statuses, [.ready])
        _ = server.handle(request("POST", "/status", body: "desconocido"))
        XCTAssertEqual(statuses.count, 1)

        let b64 = Data("Texto con ñ".utf8).base64EncodedString()
        _ = server.handle(request("POST", "/clipboard", body: b64))
        XCTAssertEqual(clips, ["Texto con ñ"])

        // Primera consulta: solo el número de secuencia.
        var (code, data) = server.handle(request("GET", "/poll", query: ["seq": "-1"]))
        XCTAssertEqual(code, 200)
        var obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertEqual(obj["seq"] as? Int, 0)
        XCTAssertNil(obj["clip"])

        server.publishClipboard("Hola desde el Mac")
        server.enqueue(command: "extend-c")
        (code, data) = server.handle(request("GET", "/poll", query: ["seq": "0"]))
        obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertEqual(obj["seq"] as? Int, 1)
        let clip = try XCTUnwrap(obj["clip"] as? String)
        XCTAssertEqual(String(decoding: Data(base64Encoded: clip)!, as: UTF8.self), "Hola desde el Mac")
        XCTAssertEqual(obj["command"] as? String, "extend-c")

        // La orden se entrega una sola vez.
        (_, data) = server.handle(request("GET", "/poll", query: ["seq": "1"]))
        obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertNil(obj["command"])
        XCTAssertNil(obj["clip"])
    }

    func testConstantTimeEquals() {
        XCTAssertTrue(GuestBridgeServer.constantTimeEquals("abc", "abc"))
        XCTAssertFalse(GuestBridgeServer.constantTimeEquals("abc", "abd"))
        XCTAssertFalse(GuestBridgeServer.constantTimeEquals("abc", "abcd"))
    }

    func testListenerAcceptsRealRequest() async throws {
        let port = GuestBridgeServer.choosePort()
        let server = GuestBridgeServer(port: port, token: "t0k3n")
        let got = expectation(description: "estado recibido")
        server.onStatus = { if $0 == .agentStarted { got.fulfill() } }
        try server.start()
        defer { server.stop() }
        try await Task.sleep(nanoseconds: 300_000_000)
        let body = "agent-started"
        let raw = "POST /status HTTP/1.1\r\nHost: 127.0.0.1\r\nX-Umbral-Token: t0k3n\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"
        let response = try await Task.detached { try Self.rawExchange(port: port, request: raw) }.value
        XCTAssertTrue(response.hasPrefix("HTTP/1.1 200"), response)
        await fulfillment(of: [got], timeout: 5)
    }

    func testFileTransferBothWays() async throws {
        let port = GuestBridgeServer.choosePort()
        let server = GuestBridgeServer(port: port, token: "t0k3n")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("umbral-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        server.incomingDirectory = dir

        // Windows → Mac: 3 MB (más de un bloque de recepción).
        var payload = Data(count: 3 * 1024 * 1024 + 17)
        for i in 0..<payload.count { payload[i] = UInt8(i % 251) }
        let received = expectation(description: "archivo recibido")
        var gotURL: URL?, gotName: String?, gotAction: IncomingAction?
        server.onFileReceived = { url, name, action in gotURL = url; gotName = name; gotAction = action; received.fulfill() }
        try server.start()
        defer { server.stop() }
        try await Task.sleep(nanoseconds: 300_000_000)

        let name = Data("Informe año.pdf".utf8).base64EncodedString()
        let escaped = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        var upload = Data("POST /upload?name=\(escaped)&action=print HTTP/1.1\r\nHost: 10.0.2.2\r\nX-Umbral-Token: t0k3n\r\nContent-Length: \(payload.count)\r\n\r\n".utf8)
        upload.append(payload)
        let uploadData = upload
        let up = try await Task.detached { try Self.rawExchange(port: port, data: uploadData) }.value
        XCTAssertTrue(String(decoding: up, as: UTF8.self).hasPrefix("HTTP/1.1 200"))
        await fulfillment(of: [received], timeout: 10)
        XCTAssertEqual(gotName, "Informe año.pdf")
        XCTAssertEqual(gotAction, .print)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(gotURL)), payload)

        // Sin token no se acepta.
        let denied = try await Task.detached {
            try Self.rawExchange(port: port, data: Data("POST /upload?name=YQ%3D%3D HTTP/1.1\r\nContent-Length: 1\r\n\r\nx".utf8))
        }.value
        XCTAssertTrue(String(decoding: denied, as: UTF8.self).hasPrefix("HTTP/1.1 403"))

        // Mac → Windows: aparece en /poll, se descarga y se confirma.
        let src = dir.appendingPathComponent("origen.bin")
        try payload.write(to: src)
        let file = OutgoingFile(url: src, name: "origen.bin", size: Int64(payload.count), isTemporary: false)
        server.enqueue(files: [file])
        let (_, pollData) = server.handle(request("GET", "/poll", query: ["seq": "0"]))
        let obj = try JSONSerialization.jsonObject(with: pollData) as! [String: Any]
        let files = try XCTUnwrap(obj["files"] as? [[String: Any]])
        XCTAssertEqual(files.first?["id"] as? String, file.id)
        let down = try await Task.detached {
            try Self.rawExchange(port: port, data: Data("GET /file?id=\(file.id) HTTP/1.1\r\nX-Umbral-Token: t0k3n\r\n\r\n".utf8))
        }.value
        let sep = try XCTUnwrap(down.range(of: Data("\r\n\r\n".utf8)))
        XCTAssertEqual(down.subdata(in: sep.upperBound..<down.endIndex), payload)

        var delivered: OutgoingFile?
        server.onFileDelivered = { delivered = $0 }
        _ = server.handle(request("POST", "/file-received", body: file.id))
        XCTAssertEqual(delivered, file)
        XCTAssertEqual(server.pendingFileCount, 0)
    }

    func testWindowsAppsAndCommandQueue() throws {
        let server = GuestBridgeServer(port: 47003, token: "t0k3n")
        var apps: [WindowsApp] = []
        server.onApps = { apps = $0 }
        let json = #"[{"Name":"Bloc de notas","AppID":"Microsoft.WindowsNotepad_8wekyb3d8bbwe!App"},{"Name":"Calculadora","AppID":"Microsoft.WindowsCalculator_8wekyb3d8bbwe!App"},{"Name":"Calculadora","AppID":"Microsoft.WindowsCalculator_8wekyb3d8bbwe!App"}]"#
        _ = server.handle(request("POST", "/apps", body: Data(json.utf8).base64EncodedString()))
        XCTAssertEqual(apps.map(\.name), ["Bloc de notas", "Calculadora"])
        // Un solo objeto (PowerShell no crea lista si solo hay uno).
        XCTAssertEqual(WindowsApp.parseList(Data(#"{"Name":"Edge","AppID":"MSEdge"}"#.utf8)).count, 1)

        // Las órdenes se entregan en orden, una por consulta, sin duplicados.
        server.enqueue(command: "list-apps")
        server.enqueue(command: "set-time:1")
        server.enqueue(command: "list-apps")
        var got: [String] = []
        for _ in 0..<3 {
            let (_, data) = server.handle(request("GET", "/poll", query: ["seq": "0"]))
            let obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            if let c = obj["command"] as? String { got.append(c) }
        }
        XCTAssertEqual(got, ["list-apps", "set-time:1"])
    }

    func testOpenURLAndClipboardImage() throws {
        let server = GuestBridgeServer(port: 47004, token: "t0k3n")
        var opened: [URL] = []
        server.onOpenURL = { opened.append($0) }
        XCTAssertEqual(server.handle(request("POST", "/open-url", body: "https://www.once.es/ ")).0, 200)
        XCTAssertEqual(server.handle(request("POST", "/open-url", body: "file:///etc/passwd")).0, 400)
        XCTAssertEqual(server.handle(request("POST", "/open-url", body: "javascript:alert(1)")).0, 400)
        XCTAssertEqual(opened.map(\.absoluteString), ["https://www.once.es/"])
        XCTAssertNotNil(GuestBridgeServer.safeURL("mailto:ana@example.com"))

        XCTAssertEqual(server.handle(request("GET", "/clipboard-image")).0, 404)
        let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])
        server.publishImage(png)
        let (code, body) = server.handle(request("GET", "/clipboard-image"))
        XCTAssertEqual(code, 200)
        XCTAssertEqual(body, png)
        let (_, poll) = server.handle(request("GET", "/poll", query: ["seq": "0"]))
        let obj = try JSONSerialization.jsonObject(with: poll) as! [String: Any]
        XCTAssertEqual(obj["imageSeq"] as? Int, 1)
    }

    func testInstallerIsMarkedToRun() throws {
        let server = GuestBridgeServer(port: 47005, token: "t0k3n")
        let f = OutgoingFile(url: URL(fileURLWithPath: "/tmp/JAWS.exe"), name: "JAWS.exe", size: 1,
                             isTemporary: false, runAfterReceiving: true)
        server.enqueue(files: [f])
        let (_, data) = server.handle(request("GET", "/poll", query: ["seq": "0"]))
        let obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let files = try XCTUnwrap(obj["files"] as? [[String: Any]])
        XCTAssertEqual(files.first?["run"] as? Bool, true)
    }

    func testSafeFileName() {
        XCTAssertEqual(GuestBridgeServer.safeFileName("C:\\Users\\ana\\nota.txt"), "nota.txt")
        XCTAssertEqual(GuestBridgeServer.safeFileName("../../etc/passwd"), "passwd")
        XCTAssertEqual(GuestBridgeServer.safeFileName("..oculto"), "oculto")
        XCTAssertNil(GuestBridgeServer.safeFileName("   "))
    }

    static func rawExchange(port: UInt16, data request: Data) throws -> Data {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        guard s >= 0 else { throw POSIXError(.EIO) }
        defer { close(s) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard rc == 0 else { throw POSIXError(.ECONNREFUSED) }
        var sent = 0
        let bytes = [UInt8](request)
        while sent < bytes.count {
            let n = bytes.withUnsafeBufferPointer { write(s, $0.baseAddress! + sent, $0.count - sent) }
            if n <= 0 { throw POSIXError(.EIO) }
            sent += n
        }
        var out = Data()
        var buf = [UInt8](repeating: 0, count: 65536)
        while true {
            let n = read(s, &buf, buf.count)
            if n <= 0 { break }
            out.append(contentsOf: buf[0..<n])
        }
        return out
    }

    /// Cliente TCP mínimo con sockets POSIX (como el agente de Windows).
    static func rawExchange(port: UInt16, request: String) throws -> String {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        guard s >= 0 else { throw POSIXError(.EIO) }
        defer { close(s) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard rc == 0 else { throw POSIXError(.ECONNREFUSED) }
        let bytes = Array(request.utf8)
        _ = bytes.withUnsafeBufferPointer { write(s, $0.baseAddress, $0.count) }
        var out = [UInt8]()
        var buf = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = read(s, &buf, buf.count)
            if n <= 0 { break }
            out.append(contentsOf: buf[0..<n])
        }
        return String(decoding: out, as: UTF8.self)
    }
}

final class ParsingTests: XCTestCase {
    func testEditionIDsFromPage() {
        let html = """
        <select id="product-edition"><option value="" selected>Select Download</option>
        <option value="3324">Windows 11 (multi-edition ISO for Arm64)</option></select>
        <option value="3113">Windows 11 (multi-edition ISO for x64 devices)</option>
        """
        XCTAssertEqual(WindowsDownloader.parseEditionIDs(from: html), ["3324"])
    }

    func testHashesFromPage() {
        let h = String(repeating: "A1", count: 32)
        let html = "<tr><td>Spanish</td><td>\(h)</td></tr><tr><td>English (United States)</td><td>\(String(repeating: "b2", count: 32))</td></tr>"
        let table = WindowsDownloader.parseHashes(from: html)
        XCTAssertEqual(table["spanish"], h.lowercased())
        XCTAssertEqual(WindowsDownloader.hash(for: WindowsLanguage.forTag("es-ES")!, in: table), h.lowercased())
        XCTAssertNotNil(WindowsDownloader.hash(for: WindowsLanguage.forTag("en-US")!, in: table))
    }

    func testSnapshotList() {
        let out = """
        Snapshot list:
        ID        TAG                               VM SIZE                DATE     VM CLOCK     ICOUNT
        1         umbral-20261128-100000-1234           0 B 2026-11-28 10:00:00 00:00:00.000          0
        2         umbral-20261128-110000-5678           0 B 2026-11-28 11:00:00 00:00:00.000          0
        """
        let list = SnapshotManager.parseList(out)
        XCTAssertEqual(list.map(\.tag), ["umbral-20261128-100000-1234", "umbral-20261128-110000-5678"])
        XCTAssertNotNil(list[0].date)
    }

    func testInsecureRedirectIsUpgraded() {
        let req = URLRequest(url: URL(string: "http://fedorapeople.org:80/groups/virt/virtio-win.iso")!)
        let fixed = FileDownloader.secureRedirect(req)
        XCTAssertEqual(fixed.url?.absoluteString, "https://fedorapeople.org/groups/virt/virtio-win.iso")
        let ok = URLRequest(url: URL(string: "https://example.org/a")!)
        XCTAssertEqual(FileDownloader.secureRedirect(ok).url, ok.url)
    }

    func testNetworkErrorsAreReadable() {
        let err = NSError(domain: NSURLErrorDomain, code: NSURLErrorAppTransportSecurityRequiresSecureConnection,
                          userInfo: [NSURLErrorFailingURLErrorKey: URL(string: "http://fedorapeople.org/x")!])
        XCTAssertTrue(ErrorDescriber.describe(err).contains("fedorapeople.org"))
    }

    func testUpdateChecksumAndLocation() {
        let h = String(repeating: "ab", count: 32)
        XCTAssertEqual(UpdateInstaller.parseChecksumFile("\(h)  build/Umbral-0.2.0.dmg\n"), h)
        XCTAssertEqual(UpdateInstaller.parseChecksumFile(h.uppercased()), h)
        XCTAssertNil(UpdateInstaller.parseChecksumFile("no es una suma"))
        XCTAssertFalse(UpdateInstaller.canReplace(appAt: URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/ABC/d/Umbral.app")))
        XCTAssertTrue(UpdateInstaller.installScript.hasPrefix("#!/bin/bash"))
    }

    func testVersionCompare() {
        XCTAssertTrue(UpdateChecker.isNewer("0.2.0", than: "0.1.9"))
        XCTAssertTrue(UpdateChecker.isNewer("1.0", than: "0.9.9"))
        XCTAssertFalse(UpdateChecker.isNewer("0.1.0", than: "0.1.0"))
        XCTAssertFalse(UpdateChecker.isNewer("0.1.0-beta", than: "0.1.0"))
        XCTAssertFalse(UpdateChecker(repository: "OWNER/umbral").isConfigured)
        XCTAssertTrue(UpdateChecker(repository: "jorge/umbral").isConfigured)
    }

    func testInstallMonitorIsTestedThroughLanguages() {
        XCTAssertEqual(WindowsLanguage.recommended(for: Locale(identifier: "es_ES")).tag, "es-ES")
        XCTAssertEqual(WindowsLanguage.recommended(for: Locale(identifier: "es_MX")).tag, "es-MX")
        XCTAssertEqual(WindowsLanguage.recommended(for: Locale(identifier: "en_US")).tag, "en-US")
        XCTAssertEqual(WindowsLanguage.recommended(for: Locale(identifier: "ca_ES")).tag, "es-ES")
    }

    func testChecksum() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("umbral-sha-\(UUID()).txt")
        try Data("abc".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(try Checksum.sha256(of: url),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}
