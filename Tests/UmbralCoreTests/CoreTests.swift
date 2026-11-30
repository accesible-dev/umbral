// SPDX-License-Identifier: MIT
import XCTest
@testable import UmbralCore

final class ConfigurationTests: XCTestCase {
    func testRoundTripAndTolerantDecoding() throws {
        var c = VMConfiguration(name: "Prueba", cpuCount: 4, memoryMB: 8192, diskGB: 64)
        c.portForwards = [PortForward(hostPort: 3390, guestPort: 3389)]
        // ISO 8601 guarda segundos enteros: se usa una fecha exacta.
        c.createdAt = Date(timeIntervalSince1970: 1_800_000_000)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let data = try enc.encode(c)
        let back = try dec.decode(VMConfiguration.self, from: data)
        XCTAssertEqual(back, c)

        // Un config.json mínimo (versión antigua) se lee con valores por defecto.
        let minimal = #"{"id":"\#(UUID().uuidString)","name":"Antigua"}"#
        let old = try dec.decode(VMConfiguration.self, from: Data(minimal.utf8))
        XCTAssertEqual(old.name, "Antigua")
        XCTAssertEqual(old.cpuCount, 4)
        XCTAssertTrue(old.capsLockAsInsert)
        XCTAssertEqual(old.installState, .pendingInstall)
    }

    func testMACAddressIsLocalUnicast() {
        for _ in 0..<50 {
            let mac = VMConfiguration.randomMACAddress()
            let first = UInt8(mac.prefix(2), radix: 16)!
            XCTAssertEqual(first & 0x02, 0x02)
            XCTAssertEqual(first & 0x01, 0x00)
            XCTAssertEqual(mac.split(separator: ":").count, 6)
        }
    }

    func testWindowsNames() {
        XCTAssertTrue(ConfigurationValidator.isValidWindowsUserName("Jorge"))
        XCTAssertTrue(ConfigurationValidator.isValidWindowsUserName("María José"))
        XCTAssertFalse(ConfigurationValidator.isValidWindowsUserName(""))
        XCTAssertFalse(ConfigurationValidator.isValidWindowsUserName("a/b"))
        XCTAssertFalse(ConfigurationValidator.isValidWindowsUserName("Administrator"))
        XCTAssertFalse(ConfigurationValidator.isValidWindowsUserName(String(repeating: "x", count: 21)))
        XCTAssertTrue(ConfigurationValidator.isValidComputerName("UMBRAL-PC"))
        XCTAssertFalse(ConfigurationValidator.isValidComputerName("12345"))
        XCTAssertFalse(ConfigurationValidator.isValidComputerName("ÑANDÚ"))
        XCTAssertFalse(ConfigurationValidator.isValidComputerName("NOMBRE-DEMASIADO-LARGO"))
    }

    func testValidatorRanges() {
        let host = HostResources(cpuCount: 8, performanceCores: 4, memoryMB: 16384, freeDiskGB: 200, isAppleSilicon: true)
        var c = VMConfiguration(name: "W", cpuCount: 4, memoryMB: 8192, diskGB: 64)
        XCTAssertTrue(ConfigurationValidator.validate(c, host: host).isEmpty)
        c.cpuCount = 8
        c.memoryMB = 16384
        c.diskGB = 10
        let issues = ConfigurationValidator.validate(c, host: host)
        XCTAssertEqual(issues.count, 3)
    }

    func testResourceAdvisor() {
        let m1 = HostResources(cpuCount: 8, performanceCores: 4, memoryMB: 8192, freeDiskGB: 100, isAppleSilicon: true)
        let r1 = ResourceAdvisor.recommend(for: m1)
        XCTAssertEqual(r1.cpuCount, 4)
        XCTAssertEqual(r1.memoryMB, 4096)   // nunca deja a macOS sin 4 GB
        XCTAssertEqual(r1.diskGB, 64)

        let big = HostResources(cpuCount: 16, performanceCores: 12, memoryMB: 65536, freeDiskGB: 1000, isAppleSilicon: true)
        let r2 = ResourceAdvisor.recommend(for: big)
        XCTAssertEqual(r2.cpuCount, 8)
        XCTAssertEqual(r2.memoryMB, 16384)

        let tight = HostResources(cpuCount: 8, performanceCores: 4, memoryMB: 16384, freeDiskGB: 70, isAppleSilicon: true)
        XCTAssertEqual(ResourceAdvisor.recommend(for: tight).diskGB, 50)
    }

    func testSanitizedFileName() {
        XCTAssertEqual(VMLibrary.sanitizedFileName("Windows: 11/ARM"), "Windows- 11-ARM")
        XCTAssertEqual(VMLibrary.sanitizedFileName("   "), "Windows")
        XCTAssertEqual(VMLibrary.sanitizedFileName(".oculto"), "_oculto")
    }
}

final class QEMUCommandTests: XCTestCase {
    private func makeBuilder(_ mutate: (inout VMConfiguration) -> Void = { _ in }, media: BootMedia = BootMedia(), tpm: Bool = false) -> QEMUCommandBuilder {
        var c = VMConfiguration(name: "Mi, Windows", cpuCount: 4, memoryMB: 8192, diskGB: 64)
        mutate(&c)
        let bundle = VMBundle(url: URL(fileURLWithPath: "/tmp/Prueba, coma.umbralvm"))
        let tools = QEMUTools(qemuSystem: URL(fileURLWithPath: "/q/qemu-system-aarch64"),
                              qemuImg: URL(fileURLWithPath: "/q/qemu-img"), swtpm: nil,
                              firmwareCode: URL(fileURLWithPath: "/q/code.fd"),
                              firmwareVarsTemplate: URL(fileURLWithPath: "/q/vars.fd"), isBundled: true)
        return QEMUCommandBuilder(config: c, bundle: bundle, tools: tools, media: media,
                                  sockets: RuntimeSockets.make(for: c.id), useTPM: tpm)
    }

    private func value(after flag: String, in args: [String]) -> [String] {
        args.enumerated().compactMap { i, a in a == flag && i + 1 < args.count ? args[i + 1] : nil }
    }

    func testBasicArguments() {
        let args = makeBuilder().arguments()
        XCTAssertEqual(value(after: "-accel", in: args), ["hvf"])
        XCTAssertEqual(value(after: "-cpu", in: args), ["host"])
        XCTAssertEqual(value(after: "-smp", in: args), ["4"])
        XCTAssertEqual(value(after: "-m", in: args), ["8192M"])
        XCTAssertTrue(args.contains("ramfb"))
        XCTAssertTrue(value(after: "-device", in: args).contains { $0.hasPrefix("nvme,") && $0.contains("bootindex=0") })
        XCTAssertTrue(value(after: "-device", in: args).contains { $0.hasPrefix("usb-audio") })
        XCTAssertTrue(value(after: "-device", in: args).contains { $0.hasPrefix("virtio-net-pci") })
        XCTAssertFalse(args.contains("tpm-tis-device,tpmdev=tpm0"))
        XCTAssertEqual(value(after: "-display", in: args), ["none"])
    }

    func testRollbackModeOnlyWhenInstalled() {
        let off = makeBuilder { $0.installState = .installed }.arguments()
        XCTAssertFalse(value(after: "-drive", in: off).contains { $0.contains("snapshot=on") })
        let on = makeBuilder { $0.installState = .installed; $0.rollbackMode = true }.arguments()
        XCTAssertTrue(value(after: "-drive", in: on).contains { $0.contains("id=disk0") && $0.contains("snapshot=on") })
        // Durante la instalación nunca se descarta nada.
        let installing = makeBuilder { $0.installState = .installing; $0.rollbackMode = true }.arguments()
        XCTAssertFalse(value(after: "-drive", in: installing).contains { $0.contains("snapshot=on") })
    }

    func testSoundCardAndBuffer() {
        let usb = value(after: "-device", in: makeBuilder().arguments())
        XCTAssertTrue(usb.contains { $0.hasPrefix("usb-audio") })
        let hda = value(after: "-device", in: makeBuilder { $0.soundCard = .hda }.arguments())
        XCTAssertFalse(hda.contains { $0.hasPrefix("usb-audio") })
        XCTAssertTrue(hda.contains("hda-output,bus=hda.0,audiodev=snd0"))
        let audiodev = value(after: "-audiodev", in: makeBuilder().arguments()).first ?? ""
        XCTAssertTrue(audiodev.contains("out.buffer-length=80000"), audiodev)
    }

    func testKeyLayoutDefaultsToPC() throws {
        let c = VMConfiguration(name: "P", cpuCount: 4, memoryMB: 8192, diskGB: 64)
        XCTAssertEqual(c.keyLayout, .pc)
        XCTAssertFalse(c.commandAsWindowsKey)
        // Una configuración antigua (con commandAsWindowsKey) pasa a la de PC.
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(c)) as! [String: Any]
        json.removeValue(forKey: "keyLayout")
        json["commandAsWindowsKey"] = true
        let old = try JSONDecoder().decode(VMConfiguration.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(old.keyLayout, .pc)
        var mac = c; mac.keyLayout = .mac
        let back = try JSONDecoder().decode(VMConfiguration.self, from: JSONEncoder().encode(mac))
        XCTAssertTrue(back.commandAsWindowsKey)
    }

    func testOldAudioBufferIsMigrated() throws {
        var c = VMConfiguration(name: "Prueba", cpuCount: 4, memoryMB: 8192, diskGB: 64)
        c.audioBufferMs = 20
        let data = try JSONEncoder().encode(c)
        let back = try JSONDecoder().decode(VMConfiguration.self, from: data)
        XCTAssertEqual(back.audioBufferMs, VMConfiguration.defaultAudioBufferMs)
        XCTAssertEqual(back.soundCard, .usb)
    }

    func testMicrophoneAddsHDAudio() {
        let off = makeBuilder().arguments()
        XCTAssertFalse(value(after: "-device", in: off).contains { $0.hasPrefix("hda-duplex") })
        let on = makeBuilder { $0.microphoneEnabled = true }.arguments()
        let devices = value(after: "-device", in: on)
        XCTAssertTrue(devices.contains("intel-hda,id=hda"))
        XCTAssertTrue(devices.contains { $0.hasPrefix("hda-duplex,bus=hda.0") })
    }

    func testCommasAreEscapedInPaths() {
        let args = makeBuilder().arguments()
        XCTAssertTrue(value(after: "-drive", in: args).contains { $0.contains("/tmp/Prueba,, coma.umbralvm/disk.qcow2") })
        XCTAssertFalse(value(after: "-name", in: args)[0].contains(","))
    }

    func testInstallMediaAndTPM() {
        let media = BootMedia(windowsISO: URL(fileURLWithPath: "/isos/win.iso"),
                              unattendISO: URL(fileURLWithPath: "/isos/u.iso"),
                              virtioISO: URL(fileURLWithPath: "/isos/virtio.iso"))
        let args = makeBuilder(media: media, tpm: true).arguments()
        let devices = value(after: "-device", in: args)
        XCTAssertEqual(devices.filter { $0.hasPrefix("usb-storage") }.count, 3)
        XCTAssertTrue(devices.contains { $0.contains("drive=winiso") && $0.contains("bootindex=1") })
        XCTAssertTrue(devices.contains("tpm-tis-device,tpmdev=tpm0"))
    }

    func testOptionalDevices() {
        let args = makeBuilder({ c in
            c.audioEnabled = false
            c.networkEnabled = false
            c.displayMode = .qemuWindow
            c.portForwards = [PortForward(hostPort: 3390, guestPort: 3389)]
        }).arguments()
        XCTAssertFalse(args.contains { $0.hasPrefix("usb-audio") })
        XCTAssertFalse(args.contains("-netdev"))
        XCTAssertEqual(value(after: "-display", in: args), ["cocoa,show-cursor=on"])

        let net = makeBuilder({ $0.portForwards = [PortForward(hostPort: 3390, guestPort: 3389)] }).arguments()
        XCTAssertTrue(value(after: "-netdev", in: net)[0].contains("hostfwd=tcp:127.0.0.1:3390-:3389"))
    }

    func testSocketPathsFitUnixLimit() {
        let s = RuntimeSockets.make(for: UUID())
        XCTAssertLessThan(s.qmp.path.utf8.count, 104)
        XCTAssertLessThan(s.tpm.path.utf8.count, 104)
    }

    func testErrorExplainer() {
        XCTAssertNotNil(QEMUErrorExplainer.explain(log: "qemu-system-aarch64: -accel hvf: Error: HV_ERROR"))
        XCTAssertNotNil(QEMUErrorExplainer.explain(log: "Failed to get \"write\" lock"))
        XCTAssertNil(QEMUErrorExplainer.explain(log: "todo bien"))
        // El fallo real visto en un Mac: debe explicarse como problema del TPM, no de HVF.
        let tpm = "qemu-system-aarch64: -device tpm-tis-device,tpmdev=tpm0: Error: ret = HV_BAD_ARGUMENT (0xfae94003, at ../accel/hvf/hvf-all.c:123)"
        XCTAssertEqual(QEMUErrorExplainer.explain(log: tpm), QEMUErrorExplainer.explain(log: "tpm"))
        XCTAssertFalse(VMConfiguration(name: "W", cpuCount: 2, memoryMB: 4096, diskGB: 40).tpmEnabled)
    }
}

final class UnattendTests: XCTestCase {
    func testXMLIsWellFormedAndComplete() throws {
        var c = VMConfiguration(name: "W", cpuCount: 4, memoryMB: 8192, diskGB: 64)
        c.windowsLanguage = "es-ES"
        c.edition = .pro
        let account = WindowsAccount(userName: "Jorge", password: "a<b>&\"c'", computerName: "UMBRAL-PC")
        let xml = UnattendGenerator(config: c, account: account, timeZoneID: "Romance Standard Time").makeXML()
        let doc = try XMLDocument(xmlString: xml, options: [])
        let root = try XCTUnwrap(doc.rootElement())
        XCTAssertEqual(root.name, "unattend")

        let passes = root.elements(forName: "settings").compactMap { $0.attribute(forName: "pass")?.stringValue }
        XCTAssertEqual(passes, ["windowsPE", "specialize", "oobeSystem"])

        // Todos los componentes son arm64.
        let components = try doc.nodes(forXPath: "//*[local-name()='component']") as? [XMLElement] ?? []
        XCTAssertFalse(components.isEmpty)
        for comp in components {
            XCTAssertEqual(comp.attribute(forName: "processorArchitecture")?.stringValue, "arm64")
        }

        // La contraseña se escapa y se recupera intacta.
        let values = try doc.nodes(forXPath: "//*[local-name()='Password']/*[local-name()='Value']").map { $0.stringValue ?? "" }
        XCTAssertEqual(values, ["a<b>&\"c'", "a<b>&\"c'"])

        XCTAssertTrue(xml.contains("VK7JG-NPHTM-C97JM-9MPGT-3V66T"))
        XCTAssertTrue(xml.contains("BypassTPMCheck"))
        XCTAssertTrue(xml.contains("<HideOnlineAccountScreens>true</HideOnlineAccountScreens>"))
        XCTAssertTrue(xml.contains("<LogonCount>1</LogonCount>"))
        XCTAssertTrue(xml.contains("firstlogon.ps1"))
        XCTAssertTrue(xml.contains("<UILanguage>es-ES</UILanguage>"))
        XCTAssertTrue(xml.contains("Romance Standard Time"))

        let cmds = try doc.nodes(forXPath: "//*[local-name()='SynchronousCommand']/*[local-name()='CommandLine']")
        XCTAssertEqual(cmds.count, 1)
    }

    func testGuestScriptsAreASCIIWithBOM() {
        for script in [GuestScripts.firstLogon, GuestScripts.agent, GuestScripts.mapShare] {
            XCTAssertTrue(script.unicodeScalars.allSatisfy { $0.isASCII }, "Los guiones deben ser ASCII")
            let data = GuestScripts.encode(script)
            XCTAssertEqual(Array(data.prefix(3)), [0xEF, 0xBB, 0xBF])
            XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\r\n"))
        }
    }

    func testConfigJSONHasNoPassword() throws {
        let c = VMConfiguration(name: "W", cpuCount: 4, memoryMB: 8192, diskGB: 64)
        let json = GuestScripts.configJSON(for: c)
        let obj = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        XCTAssertEqual(obj?["token"] as? String, c.bridgeToken)
        XCTAssertNil(obj?["password"])
    }

    func testLangIni() {
        let utf8 = Data("[Available UI Languages]\r\nes-es = 3\r\n[Fallback Languages]\r\nes-es = en-us\r\n".utf8)
        XCTAssertEqual(DiskImageInspector.parseLangIni(utf8), "es-ES")
        var utf16 = Data([0xFF, 0xFE])
        utf16.append("[Available UI Languages]\r\nen-us = 3\r\n".data(using: .utf16LittleEndian)!)
        XCTAssertEqual(DiskImageInspector.parseLangIni(utf16), "en-US")
    }

    func testTimeZoneMapping() {
        XCTAssertEqual(TimeZoneMapper.windowsID(for: TimeZone(identifier: "Europe/Madrid")!), "Romance Standard Time")
        XCTAssertNil(TimeZoneMapper.windowsID(for: TimeZone(identifier: "Asia/Kathmandu")!))
    }
}

final class PPMImageTests: XCTestCase {
    func testDecodesQEMUScreendump() throws {
        var data = Data("P6\n2 1 255\n".utf8)
        data.append(contentsOf: [255, 0, 0, 0, 0, 255])
        let (w, h, rgb) = try PPMImage.decode(data)
        XCTAssertEqual(w, 2)
        XCTAssertEqual(h, 1)
        XCTAssertEqual([UInt8](rgb), [255, 0, 0, 0, 0, 255])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("umbral-\(UUID().uuidString).ppm")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let image = try PPMImage.cgImage(contentsOf: url)
        XCTAssertEqual(image.width, 2)
        XCTAssertEqual(image.height, 1)
    }

    func testRejectsTruncatedOrOtherFormats() {
        XCTAssertThrowsError(try PPMImage.decode(Data("P3\n1 1 255\n0 0 0".utf8)))
        XCTAssertThrowsError(try PPMImage.decode(Data("P6\n2 2 255\n".utf8) + Data([1, 2, 3])))
    }
}
