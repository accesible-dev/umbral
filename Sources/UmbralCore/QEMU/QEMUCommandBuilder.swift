// SPDX-License-Identifier: MIT
import Foundation

/// Medios conectados en este arranque.
public struct BootMedia: Sendable, Equatable {
    /// ISO de Windows 11 ARM64 (solo durante la instalación).
    public var windowsISO: URL?
    /// ISO con autounattend.xml y los guiones de Umbral.
    public var unattendISO: URL?
    /// ISO de controladores virtio-win.
    public var virtioISO: URL?

    public init(windowsISO: URL? = nil, unattendISO: URL? = nil, virtioISO: URL? = nil) {
        self.windowsISO = windowsISO
        self.unattendISO = unattendISO
        self.virtioISO = virtioISO
    }
}

/// Rutas de los sockets de control de una ejecución.
public struct RuntimeSockets: Sendable, Equatable {
    public var qmp: URL
    public var tpm: URL

    /// Los sockets Unix admiten rutas de 104 bytes como máximo, por eso
    /// se crean en el directorio temporal del usuario con un nombre corto.
    public static func make(for id: UUID) -> RuntimeSockets {
        let short = id.uuidString.prefix(8).lowercased()
        let dir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return RuntimeSockets(qmp: dir.appendingPathComponent("umbral-\(short).qmp"),
                              tpm: dir.appendingPathComponent("umbral-\(short).tpm"))
    }
}

/// Construye la línea de órdenes de QEMU para Windows 11 ARM64.
///
/// Decisiones (documentadas en docs/TECNICO.md):
/// - `virt` + `hvf` + `-cpu host`: virtualización por hardware de Apple Silicon.
/// - Disco NVMe: Windows lo reconoce sin controladores adicionales.
/// - Pantalla `ramfb`: funciona con el controlador básico de Windows.
/// - Audio `usb-audio`: Windows ARM usa su controlador USB Audio integrado,
///   así que el Narrador suena desde el primer arranque. (La tarjeta
///   `intel-hda` no tiene controlador integrado en Windows ARM.)
/// - Red `virtio-net` con NAT de usuario: el controlador NetKVM se instala
///   en el primer inicio de sesión desde la ISO de virtio-win.
/// - Medios de instalación como memorias USB (`usb-storage`).
public struct QEMUCommandBuilder {
    public var config: VMConfiguration
    public var bundle: VMBundle
    public var tools: QEMUTools
    public var media: BootMedia
    public var sockets: RuntimeSockets
    public var useTPM: Bool
    /// "hvf" en un Mac con Apple Silicon. Las pruebas automáticas usan "tcg"
    /// porque los ejecutores de GitHub no ofrecen virtualización anidada.
    public var accelerator: String

    public init(config: VMConfiguration, bundle: VMBundle, tools: QEMUTools,
                media: BootMedia, sockets: RuntimeSockets, useTPM: Bool,
                accelerator: String = "hvf") {
        self.config = config
        self.bundle = bundle
        self.tools = tools
        self.media = media
        self.sockets = sockets
        self.useTPM = useTPM
        self.accelerator = accelerator
    }

    /// Escapa comas en valores de opciones de QEMU (las comas se duplican).
    static func q(_ path: String) -> String {
        path.replacingOccurrences(of: ",", with: ",,")
    }

    public func arguments() -> [String] {
        var a: [String] = []
        a += ["-name", "Umbral - \(config.name.replacingOccurrences(of: ",", with: " "))"]
        // Carpeta de datos de QEMU (ROM, mapas de teclado). Dentro de Umbral.app
        // no está donde QEMU la busca por defecto (../share/qemu).
        a += ["-L", tools.firmwareCode.deletingLastPathComponent().path]
        a += ["-machine", "virt,highmem=on"]
        a += ["-accel", accelerator]
        a += ["-cpu", accelerator == "hvf" ? "host" : "max"]
        a += ["-smp", "\(config.cpuCount)"]
        a += ["-m", "\(config.memoryMB)M"]
        a += ["-rtc", "base=localtime,clock=host"]
        a += ["-nodefaults"]
        a += ["-monitor", "none", "-serial", "none", "-parallel", "none"]

        // Firmware UEFI
        a += ["-drive", "if=pflash,format=raw,unit=0,readonly=on,file=\(Self.q(tools.firmwareCode.path))"]
        a += ["-drive", "if=pflash,format=raw,unit=1,file=\(Self.q(bundle.efiVarsURL.path))"]

        // Pantalla
        a += ["-device", "ramfb"]
        switch config.displayMode {
        case .umbralConsole: a += ["-display", "none"]
        case .qemuWindow: a += ["-display", "cocoa,show-cursor=on"]
        }

        // USB: teclado, tableta (ratón absoluto), medios y audio
        a += ["-device", "qemu-xhci,id=xhci,p2=8,p3=8"]
        a += ["-device", "usb-kbd,bus=xhci.0"]
        a += ["-device", "usb-tablet,bus=xhci.0"]

        // Disco del sistema
        // Modo deshacer: QEMU escribe los cambios en un archivo temporal que
        // se descarta al apagar (snapshot=on); el disco original no cambia.
        let rollback = config.rollbackMode && config.installState == .installed ? ",snapshot=on" : ""
        a += ["-drive", "if=none,id=disk0,format=qcow2,discard=unmap,detect-zeroes=unmap,cache=writeback\(rollback),file=\(Self.q(bundle.diskURL.path))"]
        // El disco va primero en el orden de arranque: en el primer arranque
        // está vacío y el firmware pasa a la ISO; tras el primer reinicio de
        // Windows Setup arranca ya desde el disco, de modo que el mensaje
        // "Press any key to boot from CD" no puede reiniciar la instalación.
        a += ["-device", "nvme,drive=disk0,serial=UMBRAL\(config.id.uuidString.prefix(8)),bootindex=0"]

        var bootIndex = 2
        if let iso = media.windowsISO {
            a += ["-drive", "if=none,id=winiso,media=cdrom,readonly=on,file=\(Self.q(iso.path))"]
            a += ["-device", "usb-storage,bus=xhci.0,drive=winiso,removable=on,bootindex=1"]
        }
        if let iso = media.unattendISO {
            a += ["-drive", "if=none,id=unattend,media=cdrom,readonly=on,file=\(Self.q(iso.path))"]
            a += ["-device", "usb-storage,bus=xhci.0,drive=unattend,removable=on,bootindex=\(bootIndex)"]
            bootIndex += 1
        }
        if let iso = media.virtioISO {
            a += ["-drive", "if=none,id=virtio,media=cdrom,readonly=on,file=\(Self.q(iso.path))"]
            a += ["-device", "usb-storage,bus=xhci.0,drive=virtio,removable=on,bootindex=\(bootIndex)"]
            bootIndex += 1
        }

        // Audio
        if config.audioEnabled {
            let micros = max(5, min(200, config.audioBufferMs)) * 1000
            a += ["-audiodev", "coreaudio,id=snd0,out.buffer-length=\(micros),in.buffer-length=\(micros)"]
            switch config.soundCard {
            case .usb:
                a += ["-device", "usb-audio,bus=xhci.0,audiodev=snd0"]
                // El usb-audio de QEMU solo reproduce: para el micrófono se
                // añade un controlador HD Audio con entrada (hda-duplex).
                if config.microphoneEnabled {
                    a += ["-device", "intel-hda,id=hda"]
                    a += ["-device", "hda-duplex,bus=hda.0,audiodev=snd0"]
                }
            case .hda:
                a += ["-device", "intel-hda,id=hda"]
                a += ["-device", (config.microphoneEnabled ? "hda-duplex" : "hda-output") + ",bus=hda.0,audiodev=snd0"]
            }
        }

        // Red NAT
        if config.networkEnabled {
            var netdev = "user,id=net0"
            for fwd in config.portForwards {
                netdev += ",hostfwd=\(fwd.proto):127.0.0.1:\(fwd.hostPort)-:\(fwd.guestPort)"
            }
            a += ["-netdev", netdev]
            // romfile= desactiva la ROM de arranque por red (efi-virtio.rom):
            // Windows no la necesita y así QEMU no depende de ese archivo.
            a += ["-device", "virtio-net-pci,netdev=net0,mac=\(config.macAddress),romfile="]
        }

        // Generador de números aleatorios (acelera el arranque de Windows)
        a += ["-object", "rng-random,id=rng0,filename=/dev/urandom"]
        a += ["-device", "virtio-rng-pci,rng=rng0"]

        // TPM 2.0 virtual
        if useTPM {
            a += ["-chardev", "socket,id=chrtpm,path=\(Self.q(sockets.tpm.path))"]
            a += ["-tpmdev", "emulator,id=tpm0,chardev=chrtpm"]
            a += ["-device", "tpm-tis-device,tpmdev=tpm0"]
        }

        // Control por QMP
        a += ["-qmp", "unix:\(Self.q(sockets.qmp.path)),server=on,wait=off"]
        a += ["-boot", "menu=off,strict=off"]
        return a
    }

    /// Argumentos de swtpm (TPM 2.0 por software).
    public func swtpmArguments() -> [String] {
        [
            "socket",
            "--tpm2",
            "--tpmstate", "dir=\(bundle.tpmDirectory.path)",
            "--ctrl", "type=unixio,path=\(sockets.tpm.path)",
            "--log", "file=\(bundle.swtpmLogURL.path),level=2",
            "--terminate"
        ]
    }
}
