// SPDX-License-Identifier: MIT
import XCTest
@testable import UmbralCore

/// Prueba real con QEMU (sin Windows): crea una máquina en una carpeta
/// temporal, arranca QEMU con exactamente los argumentos que genera Umbral
/// (con TCG en vez de HVF), habla con él por QMP y lo apaga.
///
/// Solo se ejecuta si UMBRAL_QEMU_INTEGRATION=1 y QEMU está instalado
/// (lo hace la integración continua de GitHub).
final class QEMUIntegrationTests: XCTestCase {
    func testBootFirmwareAndQMP() async throws {
        guard ProcessInfo.processInfo.environment["UMBRAL_QEMU_INTEGRATION"] == "1" else {
            throw XCTSkip("UMBRAL_QEMU_INTEGRATION no está activado")
        }
        // Con UMBRAL_APP_PATH se prueba el QEMU integrado en Umbral.app
        // (la integración continua lo hace con Homebrew oculto).
        let appPath = ProcessInfo.processInfo.environment["UMBRAL_APP_PATH"]
        let toolsBundle = appPath.flatMap { Bundle(url: URL(fileURLWithPath: $0)) } ?? Bundle(for: Self.self)
        let tools = try QEMUTools.locate(bundle: toolsBundle)
        if appPath != nil { XCTAssertTrue(tools.isBundled, "Debe usarse el QEMU integrado en la app") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("umbral-it-\(UUID().uuidString)")
        let library = VMLibrary(root: root)
        defer { try? FileManager.default.removeItem(at: root) }

        var config = VMConfiguration(name: "Prueba, integración", cpuCount: 2, memoryMB: 1024, diskGB: 40)
        config.audioEnabled = false          // el ejecutor no tiene salida de audio
        config.tpmEnabled = false
        config.installState = .installed
        config.portForwards = [PortForward(hostPort: GuestBridgeServer.choosePort(), guestPort: 3389)]
        let bundle = try await library.create(config, tools: tools)

        // Disco dinámico creado con el tamaño pedido
        let info = try await Shell.runChecked(tools.qemuImg.path, ["info", "--output=json", bundle.diskURL.path])
        let json = try JSONSerialization.jsonObject(with: Data(info.stdout.utf8)) as? [String: Any]
        XCTAssertEqual(json?["format"] as? String, "qcow2")
        XCTAssertEqual((json?["virtual-size"] as? NSNumber)?.int64Value, 40 * 1024 * 1024 * 1024)

        // Medio de prueba conectado como memoria USB (igual que las ISO)
        let staging = root.appendingPathComponent("iso", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try Data("hola".utf8).write(to: staging.appendingPathComponent("leeme.txt"))
        let iso = root.appendingPathComponent("prueba.iso")
        try await Shell.runChecked("/usr/bin/hdiutil", ["makehybrid", "-iso", "-joliet", "-o", iso.path, staging.path])

        let sockets = RuntimeSockets.make(for: config.id)
        try? FileManager.default.removeItem(at: sockets.qmp)
        let builder = QEMUCommandBuilder(config: config, bundle: bundle, tools: tools,
                                         media: BootMedia(windowsISO: iso, unattendISO: iso, virtioISO: nil),
                                         sockets: sockets, useTPM: false, accelerator: "tcg")
        let process = Process()
        process.executableURL = tools.qemuSystem
        process.arguments = builder.arguments()
        let errPipe = Pipe()
        process.standardError = errPipe
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        defer { if process.isRunning { process.terminate() } }

        let qmp = QMPClient()
        do {
            try await qmp.connect(path: sockets.qmp.path, timeout: 30)
        } catch {
            let stderr = String(decoding: errPipe.fileHandleForReading.availableData, as: UTF8.self)
            XCTFail("QEMU no aceptó los argumentos: \(stderr)")
            throw error
        }
        let status = try await qmp.queryStatus()
        XCTAssertEqual(status, "running")

        // Pausa y reanudación
        try await qmp.pause()
        let paused = try await qmp.queryStatus()
        XCTAssertEqual(paused, "paused")
        try await qmp.resume()

        // Teclado: una pulsación y una combinación
        try await qmp.keyEvent(qcode: "a", down: true)
        try await qmp.keyEvent(qcode: "a", down: false)
        try await qmp.sendKeys(["ctrl", "alt", "delete"])

        // Conexión y desconexión en caliente de un disco USB (disco de intercambio)
        let xchg = root.appendingPathComponent("xchg.img")
        FileManager.default.createFile(atPath: xchg.path, contents: nil)
        let h = try FileHandle(forWritingTo: xchg)
        try h.truncate(atOffset: 64 * 1024 * 1024)
        try h.close()
        try await qmp.attachUSBDisk(id: "umbralxchg", imagePath: xchg.path, readOnly: false)
        try await qmp.detachUSBDisk(id: "umbralxchg")

        // Captura de pantalla (ramfb aún puede no tener imagen: solo se comprueba que la orden existe)
        let shot = root.appendingPathComponent("shot.png")
        _ = try? await qmp.screendump(to: shot)

        try? await qmp.quit()
        for _ in 0..<50 where process.isRunning { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertFalse(process.isRunning)

        // Instantáneas con la máquina apagada
        let snaps = SnapshotManager(bundle: bundle, tools: tools)
        let s = try await snaps.create(name: "Antes de actualizar")
        var list = try await snaps.list()
        XCTAssertEqual(list.map(\.name), ["Antes de actualizar"])
        try await snaps.restore(s)
        try await snaps.delete(s)
        list = try await snaps.list()
        XCTAssertTrue(list.isEmpty)

        // Ampliación del disco
        try await snaps.resizeDisk(toGB: 48)
        let info2 = try await Shell.runChecked(tools.qemuImg.path, ["info", "--output=json", bundle.diskURL.path])
        let json2 = try JSONSerialization.jsonObject(with: Data(info2.stdout.utf8)) as? [String: Any]
        XCTAssertEqual((json2?["virtual-size"] as? NSNumber)?.int64Value, 48 * 1024 * 1024 * 1024)
    }

    func testUnattendMediaBuilds() async throws {
        guard ProcessInfo.processInfo.environment["UMBRAL_QEMU_INTEGRATION"] == "1" else {
            throw XCTSkip("UMBRAL_QEMU_INTEGRATION no está activado")
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("umbral-it-\(UUID().uuidString)")
        let bundle = VMBundle(url: root.appendingPathComponent("Prueba.umbralvm"))
        try FileManager.default.createDirectory(at: bundle.url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let config = VMConfiguration(name: "Prueba", cpuCount: 2, memoryMB: 4096, diskGB: 40)
        let iso = try await UnattendMediaBuilder.build(
            config: config, account: WindowsAccount(userName: "Prueba", password: "secreto", computerName: "PRUEBA"),
            bundle: bundle)
        // La ISO se puede montar y contiene autounattend.xml en la raíz.
        let found = try await DiskImageInspector.withMounted(iso) { mount in
            (DiskImageInspector.find("autounattend.xml", in: mount) != nil,
             DiskImageInspector.find("umbral/firstlogon.ps1", in: mount) != nil)
        }
        XCTAssertTrue(found.0)
        XCTAssertTrue(found.1)
        let perms = try FileManager.default.attributesOfItem(atPath: iso.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(perms?.intValue, 0o600)
        UnattendMediaBuilder.remove(from: bundle)
        XCTAssertFalse(FileManager.default.fileExists(atPath: iso.path))
    }
}
