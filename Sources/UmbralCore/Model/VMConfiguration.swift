// SPDX-License-Identifier: MIT
import Foundation

/// Lector de pantalla que se configura dentro de Windows.
public enum GuestScreenReader: String, Codable, CaseIterable, Sendable {
    /// Narrador, incluido en Windows.
    case narrator
    /// NVDA: el Narrador habla mientras NVDA se descarga e instala en el
    /// primer inicio de sesión; después NVDA lo sustituye.
    case nvda

    public var localizedName: String { L10n.tr("screenReader.\(rawValue)") }
}

/// Edición de Windows 11 que se instala con la clave genérica de instalación
/// publicada por Microsoft. No activa Windows: el usuario necesita su licencia.
public enum WindowsEdition: String, Codable, CaseIterable, Sendable {
    case pro
    case home

    /// Claves genéricas de instalación (no de activación) documentadas por
    /// Microsoft para seleccionar la edición durante la instalación.
    public var genericInstallKey: String {
        switch self {
        case .pro: return "VK7JG-NPHTM-C97JM-9MPGT-3V66T"
        case .home: return "YTMG3-N6DKC-DKB77-7M9GH-8HVX7"
        }
    }

    public var localizedName: String { L10n.tr("edition.\(rawValue)") }
}

/// Dónde se muestra la imagen de Windows.
public enum DisplayMode: String, Codable, CaseIterable, Sendable {
    /// Sin ventana de QEMU. Umbral muestra capturas periódicas en su consola.
    case umbralConsole
    /// Ventana gráfica propia de QEMU (útil para una persona que ve la pantalla).
    case qemuWindow

    public var localizedName: String { L10n.tr("display.\(rawValue)") }
}

/// Qué hacen en Windows las teclas Comando y Opción del Mac.
public enum KeyLayout: String, Codable, CaseIterable, Sendable {
    /// Por posición, como un teclado de PC: la tecla junto a la barra
    /// espaciadora (Comando) es Alt y la siguiente (Opción) es Windows.
    case pc
    /// Por función, como Boot Camp: Comando es Windows y Opción es Alt.
    case mac

    public var localizedName: String { L10n.tr("keyLayout.\(rawValue)") }
}

/// Tarjeta de sonido que ve Windows.
public enum SoundCard: String, Codable, CaseIterable, Sendable {
    /// Audio USB (controlador integrado de Windows ARM).
    case usb
    /// High Definition Audio (también integrado en Windows ARM).
    case hda

    public var localizedName: String { L10n.tr("soundCard.\(rawValue)") }
}

/// Qué hacer con los dispositivos USB conectados mientras Windows funciona.
public enum USBPolicy: String, Codable, CaseIterable, Sendable {
    case keepOnMac
    case askEachTime

    public var localizedName: String { L10n.tr("usbPolicy.\(rawValue)") }
}

/// Fase de vida de la máquina.
public enum InstallState: String, Codable, Sendable {
    /// Creada, falta el medio de instalación o aún no se ha arrancado.
    case pendingInstall
    /// Windows Setup en curso.
    case installing
    /// Windows instalado; el primer inicio de sesión ya informó a Umbral.
    case installed
    /// Máquina importada o creada sin instalación automática.
    case manual
}

/// Reenvío de un puerto del Mac (127.0.0.1) a Windows.
public struct PortForward: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID = UUID()
    public var hostPort: UInt16
    public var guestPort: UInt16
    public var proto: String = "tcp"

    public init(hostPort: UInt16, guestPort: UInt16, proto: String = "tcp") {
        self.hostPort = hostPort
        self.guestPort = guestPort
        self.proto = proto
    }
}

/// Configuración persistente de una máquina virtual (config.json).
///
/// No contiene contraseñas: la contraseña de la cuenta de Windows solo
/// existe dentro del medio de respuestas desatendidas, que se borra
/// en cuanto la instalación termina.
public struct VMConfiguration: Codable, Identifiable, Hashable, Sendable {
    public static let currentSchema = 1

    public var schema: Int = VMConfiguration.currentSchema
    public var id: UUID
    public var name: String
    public var createdAt: Date

    // Recursos
    public var cpuCount: Int
    public var memoryMB: Int
    public var diskGB: Int

    // Instalación
    public var installState: InstallState
    public var installerISOPath: String?
    public var windowsLanguage: String          // p. ej. "es-ES"
    public var keyboardLayout: String           // p. ej. "es-ES"
    public var edition: WindowsEdition
    public var screenReader: GuestScreenReader
    public var windowsUserName: String
    public var computerName: String

    // Dispositivos y opciones
    public var displayMode: DisplayMode
    public var tpmEnabled: Bool
    public var audioEnabled: Bool
    public var audioBufferMs: Int
    public var soundCard: SoundCard
    public static let defaultAudioBufferMs = 80
    /// Micrófono del Mac en Windows (controlador HD Audio; experimental).
    public var microphoneEnabled: Bool
    public var networkEnabled: Bool
    public var macAddress: String
    public var portForwards: [PortForward]
    public var usbPolicy: USBPolicy
    public var exchangeDiskGB: Int

    // Teclado
    /// Convierte Bloq Mayús en la tecla Insertar mientras el teclado está en
    /// Windows, para usarla como tecla modificadora de NVDA, JAWS o Narrador.
    public var capsLockAsInsert: Bool
    /// Distribución de Comando y Opción (por defecto, como un PC).
    public var keyLayout: KeyLayout
    /// La tecla Comando actúa como tecla Windows (distribución «como un Mac»).
    public var commandAsWindowsKey: Bool { keyLayout == .mac }

    // Puente con Windows (agente de Umbral dentro del invitado)
    public var bridgePort: UInt16
    public var bridgeToken: String
    public var clipboardSharing: Bool
    /// Permite enviar archivos entre el Mac y Windows a través del agente.
    public var fileSharing: Bool

    // Arranque
    /// Modo deshacer: los cambios en el disco de Windows se descartan al apagar.
    public var rollbackMode: Bool
    /// Encender esta máquina automáticamente al abrir Umbral.
    public var autoStart: Bool
    /// Instantáneas automáticas al apagar: cuántas conservar (0 = desactivadas).
    public var autoSnapshotsKeep: Int

    /// Tamaño de disco pendiente de aplicar dentro de Windows (ampliar C:).
    public var pendingPartitionExtend: Bool

    public init(id: UUID = UUID(), name: String, cpuCount: Int, memoryMB: Int, diskGB: Int) {
        self.id = id
        self.name = name
        self.createdAt = Date()
        self.cpuCount = cpuCount
        self.memoryMB = memoryMB
        self.diskGB = diskGB
        self.installState = .pendingInstall
        self.installerISOPath = nil
        self.windowsLanguage = "es-ES"
        self.keyboardLayout = "es-ES"
        self.edition = .pro
        self.screenReader = .narrator
        self.windowsUserName = "Usuario"
        self.computerName = "UMBRAL-PC"
        self.displayMode = .umbralConsole
        // El TPM con HVF falla en algunos Mac (HV_BAD_ARGUMENT); Windows se
        // instala sin él gracias a LabConfig. Se puede activar en la configuración.
        self.tpmEnabled = false
        self.audioEnabled = true
        // 20 ms cortaba la voz del lector de pantalla (huecos de varios segundos).
        self.audioBufferMs = Self.defaultAudioBufferMs
        self.soundCard = .usb
        self.microphoneEnabled = false
        self.networkEnabled = true
        self.macAddress = VMConfiguration.randomMACAddress()
        self.portForwards = []
        self.usbPolicy = .keepOnMac
        self.exchangeDiskGB = 8
        self.capsLockAsInsert = true
        self.keyLayout = .pc
        self.bridgePort = 0
        self.bridgeToken = VMConfiguration.randomToken()
        self.clipboardSharing = true
        self.fileSharing = true
        self.rollbackMode = false
        self.autoStart = false
        self.autoSnapshotsKeep = 0
        self.pendingPartitionExtend = false
    }

    // MARK: Decodificación tolerante
    //
    // Las versiones futuras pueden añadir campos. Al leer un config.json
    // antiguo, los campos ausentes toman el valor por defecto en vez de
    // impedir que la máquina se abra.

    enum CodingKeys: String, CodingKey {
        case schema, id, name, createdAt, cpuCount, memoryMB, diskGB
        case installState, installerISOPath, windowsLanguage, keyboardLayout, edition
        case screenReader, windowsUserName, computerName, displayMode, tpmEnabled
        case audioEnabled, audioBufferMs, soundCard, networkEnabled, macAddress, portForwards
        case usbPolicy, exchangeDiskGB, capsLockAsInsert, keyLayout
        case bridgePort, bridgeToken, clipboardSharing, pendingPartitionExtend
        case fileSharing, rollbackMode, autoStart, autoSnapshotsKeep, microphoneEnabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(UUID.self, forKey: .id)
        let name = try c.decode(String.self, forKey: .name)
        let cpu = try c.decodeIfPresent(Int.self, forKey: .cpuCount) ?? 4
        let mem = try c.decodeIfPresent(Int.self, forKey: .memoryMB) ?? 8192
        let disk = try c.decodeIfPresent(Int.self, forKey: .diskGB) ?? 64
        self.init(id: id, name: name, cpuCount: cpu, memoryMB: mem, diskGB: disk)
        schema = try c.decodeIfPresent(Int.self, forKey: .schema) ?? 1
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? createdAt
        installState = try c.decodeIfPresent(InstallState.self, forKey: .installState) ?? installState
        installerISOPath = try c.decodeIfPresent(String.self, forKey: .installerISOPath)
        windowsLanguage = try c.decodeIfPresent(String.self, forKey: .windowsLanguage) ?? windowsLanguage
        keyboardLayout = try c.decodeIfPresent(String.self, forKey: .keyboardLayout) ?? keyboardLayout
        edition = try c.decodeIfPresent(WindowsEdition.self, forKey: .edition) ?? edition
        screenReader = try c.decodeIfPresent(GuestScreenReader.self, forKey: .screenReader) ?? screenReader
        windowsUserName = try c.decodeIfPresent(String.self, forKey: .windowsUserName) ?? windowsUserName
        computerName = try c.decodeIfPresent(String.self, forKey: .computerName) ?? computerName
        displayMode = try c.decodeIfPresent(DisplayMode.self, forKey: .displayMode) ?? displayMode
        tpmEnabled = try c.decodeIfPresent(Bool.self, forKey: .tpmEnabled) ?? tpmEnabled
        audioEnabled = try c.decodeIfPresent(Bool.self, forKey: .audioEnabled) ?? audioEnabled
        audioBufferMs = try c.decodeIfPresent(Int.self, forKey: .audioBufferMs) ?? audioBufferMs
        // Las máquinas creadas con el valor antiguo (20 ms) pasan al nuevo.
        if audioBufferMs == 20 { audioBufferMs = Self.defaultAudioBufferMs }
        soundCard = try c.decodeIfPresent(SoundCard.self, forKey: .soundCard) ?? .usb
        networkEnabled = try c.decodeIfPresent(Bool.self, forKey: .networkEnabled) ?? networkEnabled
        macAddress = try c.decodeIfPresent(String.self, forKey: .macAddress) ?? macAddress
        portForwards = try c.decodeIfPresent([PortForward].self, forKey: .portForwards) ?? []
        usbPolicy = try c.decodeIfPresent(USBPolicy.self, forKey: .usbPolicy) ?? usbPolicy
        exchangeDiskGB = try c.decodeIfPresent(Int.self, forKey: .exchangeDiskGB) ?? exchangeDiskGB
        capsLockAsInsert = try c.decodeIfPresent(Bool.self, forKey: .capsLockAsInsert) ?? capsLockAsInsert
        // Desde la 2.2 la distribución por defecto es la de un PC, también en
        // las máquinas ya creadas (antes no se podía elegir).
        keyLayout = try c.decodeIfPresent(KeyLayout.self, forKey: .keyLayout) ?? .pc
        bridgePort = try c.decodeIfPresent(UInt16.self, forKey: .bridgePort) ?? 0
        bridgeToken = try c.decodeIfPresent(String.self, forKey: .bridgeToken) ?? bridgeToken
        clipboardSharing = try c.decodeIfPresent(Bool.self, forKey: .clipboardSharing) ?? clipboardSharing
        pendingPartitionExtend = try c.decodeIfPresent(Bool.self, forKey: .pendingPartitionExtend) ?? false
        fileSharing = try c.decodeIfPresent(Bool.self, forKey: .fileSharing) ?? true
        rollbackMode = try c.decodeIfPresent(Bool.self, forKey: .rollbackMode) ?? false
        autoStart = try c.decodeIfPresent(Bool.self, forKey: .autoStart) ?? false
        autoSnapshotsKeep = try c.decodeIfPresent(Int.self, forKey: .autoSnapshotsKeep) ?? 0
        microphoneEnabled = try c.decodeIfPresent(Bool.self, forKey: .microphoneEnabled) ?? false
    }

    /// Dirección MAC localmente administrada (bit 0x02) y unicast.
    public static func randomMACAddress() -> String {
        var bytes = (0..<6).map { _ in UInt8.random(in: 0...255) }
        bytes[0] = (bytes[0] | 0x02) & 0xFE
        return bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
    }

    public static func randomToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255) }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// Descripción hablada de los recursos, p. ej. "4 núcleos, 8 GB de memoria, disco de 64 GB".
    public var resourceSummary: String {
        L10n.tr("vm.resourceSummary %ld %ld %ld", cpuCount, memoryMB / 1024, diskGB)
    }
}

/// Validación de los valores que introduce el usuario.
public enum ConfigurationValidator {
    public static let minCPU = 2
    public static let minMemoryMB = 4096
    public static let minDiskGB = 40
    public static let maxDiskGB = 2048

    public enum Issue: Equatable, Sendable {
        case nameEmpty
        case nameInvalidCharacters
        case cpuOutOfRange(min: Int, max: Int)
        case memoryOutOfRange(minMB: Int, maxMB: Int)
        case diskOutOfRange(min: Int, max: Int)
        case userNameInvalid
        case computerNameInvalid

        public var message: String {
            switch self {
            case .nameEmpty: return L10n.tr("validation.nameEmpty")
            case .nameInvalidCharacters: return L10n.tr("validation.nameInvalid")
            case let .cpuOutOfRange(min, max): return L10n.tr("validation.cpu %ld %ld", min, max)
            case let .memoryOutOfRange(minMB, maxMB): return L10n.tr("validation.memory %ld %ld", minMB / 1024, maxMB / 1024)
            case let .diskOutOfRange(min, max): return L10n.tr("validation.disk %ld %ld", min, max)
            case .userNameInvalid: return L10n.tr("validation.userName")
            case .computerNameInvalid: return L10n.tr("validation.computerName")
            }
        }
    }

    public static func validate(_ c: VMConfiguration, host: HostResources) -> [Issue] {
        var issues: [Issue] = []
        let trimmed = c.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { issues.append(.nameEmpty) }
        if trimmed.contains("/") || trimmed.contains(":") { issues.append(.nameInvalidCharacters) }
        let maxCPU = max(minCPU, host.cpuCount - 1)
        if c.cpuCount < minCPU || c.cpuCount > maxCPU { issues.append(.cpuOutOfRange(min: minCPU, max: maxCPU)) }
        let maxMem = max(minMemoryMB, host.memoryMB - 4096)
        if c.memoryMB < minMemoryMB || c.memoryMB > maxMem {
            issues.append(.memoryOutOfRange(minMB: minMemoryMB, maxMB: maxMem))
        }
        if c.diskGB < minDiskGB || c.diskGB > maxDiskGB { issues.append(.diskOutOfRange(min: minDiskGB, max: maxDiskGB)) }
        if !isValidWindowsUserName(c.windowsUserName) { issues.append(.userNameInvalid) }
        if !isValidComputerName(c.computerName) { issues.append(.computerNameInvalid) }
        return issues
    }

    /// Nombres de usuario locales de Windows: 1–20 caracteres, sin
    /// " / \ [ ] : ; | = , + * ? < > @ y sin ser solo puntos o espacios.
    public static func isValidWindowsUserName(_ name: String) -> Bool {
        let forbidden = CharacterSet(charactersIn: "\"/\\[]:;|=,+*?<>@%")
        guard (1...20).contains(name.count),
              name.rangeOfCharacter(from: forbidden) == nil,
              name.rangeOfCharacter(from: .controlCharacters) == nil else { return false }
        let stripped = name.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if stripped.isEmpty { return false }
        let reserved = ["administrator", "administrador", "guest", "invitado", "defaultaccount", "system"]
        return !reserved.contains(name.lowercased())
    }

    /// Nombres NetBIOS: 1–15 caracteres, letras ASCII, dígitos y guiones,
    /// sin ser solo dígitos.
    public static func isValidComputerName(_ name: String) -> Bool {
        guard (1...15).contains(name.count) else { return false }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-")
        guard name.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        if name.hasPrefix("-") || name.hasSuffix("-") { return false }
        return !name.allSatisfy(\.isNumber)
    }
}
