// SPDX-License-Identifier: MIT
import Foundation

/// Estado de ejecución observable por la interfaz.
public enum RunState: Equatable, Sendable {
    case stopped
    case starting
    case running
    case paused
    case stopping
    case failed(String)

    public var localizedName: String {
        switch self {
        case .stopped: return L10n.tr("state.stopped")
        case .starting: return L10n.tr("state.starting")
        case .running: return L10n.tr("state.running")
        case .paused: return L10n.tr("state.paused")
        case .stopping: return L10n.tr("state.stopping")
        case let .failed(reason): return L10n.tr("state.failed %@", reason)
        }
    }

    public var isActive: Bool {
        switch self {
        case .starting, .running, .paused, .stopping: return true
        default: return false
        }
    }
}

/// Eventos que el ejecutor comunica a la interfaz.
public enum RunnerEvent: Sendable {
    case stateChanged(RunState)
    case guestReset(count: Int)
    case guestShutdown
    case processExited(status: Int32, unexpected: Bool, logTail: String)
    case diagnostic(String)
    /// QEMU no aceptó el TPM y la máquina arrancó sin él.
    case tpmRejected
}

/// Arranca y controla un proceso de QEMU (y swtpm si procede).
public final class VMRunner: @unchecked Sendable {
    public let bundle: VMBundle
    public private(set) var config: VMConfiguration
    public let tools: QEMUTools
    public let qmp = QMPClient()

    private var qemuProcess: Process?
    private var tpmProcess: Process?
    private var sockets: RuntimeSockets
    private var resetCount = 0
    private var stopRequested = false
    /// Verdadero mientras se arranca QEMU (un cierre no es una caída).
    private var launching = false
    private let stateLock = NSLock()
    private var _state: RunState = .stopped

    public var onEvent: ((RunnerEvent) -> Void)?

    public var state: RunState {
        stateLock.lock(); defer { stateLock.unlock() }
        return _state
    }

    public init(bundle: VMBundle, config: VMConfiguration, tools: QEMUTools) {
        self.bundle = bundle
        self.config = config
        self.tools = tools
        self.sockets = RuntimeSockets.make(for: config.id)
    }

    private func setState(_ s: RunState) {
        stateLock.lock(); _state = s; stateLock.unlock()
        onEvent?(.stateChanged(s))
    }

    public var processIdentifier: Int32? { qemuProcess?.processIdentifier }

    /// Arranca la máquina.
    public func start(config newConfig: VMConfiguration, media: BootMedia) async throws {
        guard !state.isActive else { return }
        config = newConfig
        stopRequested = false
        resetCount = 0
        setState(.starting)
        let fm = FileManager.default
        try? fm.createDirectory(at: bundle.logsDirectory, withIntermediateDirectories: true)
        try? fm.removeItem(at: sockets.qmp)
        try? fm.removeItem(at: sockets.tpm)

        do {
            var useTPM = false
            if config.tpmEnabled, let swtpm = tools.swtpm {
                useTPM = try await startTPMAndWait(swtpm)
                if !useTPM {
                    Log.warn("swtpm no creó su socket; se arranca sin TPM")
                    onEvent?(.diagnostic(L10n.tr("diag.tpmUnavailable")))
                }
            } else if config.tpmEnabled {
                onEvent?(.diagnostic(L10n.tr("diag.tpmMissing")))
            }

            do {
                try await launchQEMU(media: media, useTPM: useTPM)
            } catch _ where useTPM && Self.tail(of: bundle.qemuLogURL).lowercased().contains("tpm") {
                // Con algunas combinaciones de macOS y QEMU, la aceleración HVF
                // rechaza el dispositivo TPM (HV_BAD_ARGUMENT). Windows se
                // instala igualmente sin TPM, así que se reintenta sin él.
                Log.warn("QEMU rechazó el TPM; se reintenta sin TPM")
                tpmProcess?.terminate()
                tpmProcess = nil
                onEvent?(.tpmRejected)
                try await launchQEMU(media: media, useTPM: false)
            }
            setState(.running)
        } catch {
            Log.error("Fallo al arrancar: \(error.localizedDescription)")
            launching = false
            qemuProcess?.terminate()
            tpmProcess?.terminate()
            let tail = Self.tail(of: bundle.qemuLogURL)
            setState(.failed(error.localizedDescription))
            throw VMRunnerError.startFailed(error.localizedDescription, tail)
        }
    }

    /// Lanza QEMU y espera a que responda por QMP. Mientras dura, un cierre
    /// de QEMU no se anuncia como caída: lo gestiona quien llama.
    private func launchQEMU(media: BootMedia, useTPM: Bool) async throws {
        let fm = FileManager.default
        try? fm.removeItem(at: sockets.qmp)
        let builder = QEMUCommandBuilder(config: config, bundle: bundle, tools: tools,
                                         media: media, sockets: sockets, useTPM: useTPM)
        let args = builder.arguments()
        Log.info("QEMU: \(args.joined(separator: " "))")

        let process = Process()
        process.executableURL = tools.qemuSystem
        process.arguments = args
        process.currentDirectoryURL = bundle.url
        fm.createFile(atPath: bundle.qemuLogURL.path, contents: nil)
        let logHandle = try FileHandle(forWritingTo: bundle.qemuLogURL)
        process.standardOutput = logHandle
        process.standardError = logHandle
        process.standardInput = FileHandle.nullDevice
        process.terminationHandler = { [weak self] proc in
            try? logHandle.close()
            self?.processDidExit(proc)
        }
        launching = true
        try process.run()
        qemuProcess = process

        qmp.onEvent = { [weak self] name, data in self?.handleQMPEvent(name, data) }
        qmp.onDisconnect = { Log.info("QMP desconectado") }
        do {
            try await qmp.connect(path: sockets.qmp.path, timeout: 20, isAlive: { process.isRunning })
        } catch {
            if process.isRunning { process.terminate() }
            // Se espera a que termine para leer su registro completo.
            for _ in 0..<20 where process.isRunning { try? await Task.sleep(nanoseconds: 100_000_000) }
            throw error
        }
        launching = false
    }

    private func startTPMAndWait(_ swtpm: URL) async throws -> Bool {
        try? FileManager.default.removeItem(at: sockets.tpm)
        try startTPM(swtpm)
        let ok = try await waitForFile(sockets.tpm, seconds: 5)
        if !ok { tpmProcess?.terminate() }
        return ok
    }

    private func startTPM(_ swtpm: URL) throws {
        try FileManager.default.createDirectory(at: bundle.tpmDirectory, withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = swtpm
        p.arguments = QEMUCommandBuilder(config: config, bundle: bundle, tools: tools,
                                         media: BootMedia(), sockets: sockets, useTPM: true).swtpmArguments()
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        try p.run()
        tpmProcess = p
    }

    private func waitForFile(_ url: URL, seconds: Double) async throws -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if FileManager.default.fileExists(atPath: url.path) { return true }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        return false
    }

    private func handleQMPEvent(_ name: String, _ data: QMPClient.JSON) {
        switch name {
        case "STOP":
            if state == .running { setState(.paused) }
        case "RESUME":
            if state == .paused || state == .starting { setState(.running) }
        case "RESET":
            resetCount += 1
            onEvent?(.guestReset(count: resetCount))
        case "SHUTDOWN":
            onEvent?(.guestShutdown)
        default:
            break
        }
    }

    private func processDidExit(_ proc: Process) {
        if launching {
            // Fallo durante el arranque: lo gestiona start(), que puede reintentar.
            Log.info("QEMU terminó durante el arranque con estado \(proc.terminationStatus)")
            return
        }
        tpmProcess?.terminate()
        tpmProcess = nil
        qemuProcess = nil
        try? FileManager.default.removeItem(at: sockets.qmp)
        try? FileManager.default.removeItem(at: sockets.tpm)
        let unexpected = !stopRequested && proc.terminationStatus != 0
        let tail = unexpected ? Self.tail(of: bundle.qemuLogURL) : ""
        Log.info("QEMU terminó con estado \(proc.terminationStatus)")
        onEvent?(.processExited(status: proc.terminationStatus, unexpected: unexpected, logTail: tail))
        if unexpected {
            setState(.failed(L10n.tr("error.qemu.exited %ld", Int(proc.terminationStatus))))
        } else {
            setState(.stopped)
        }
    }

    // MARK: Control

    public func pause() async throws { try await qmp.pause() }
    public func resume() async throws { try await qmp.resume() }

    /// Apagado ordenado (botón de encendido ACPI). Windows tarda unos segundos.
    public func requestShutdown() async throws {
        let wasPaused = state == .paused
        stopRequested = true
        setState(.stopping)
        if wasPaused { try? await qmp.resume() }
        try await qmp.systemPowerdown()
    }

    /// Apagado forzado: equivale a desenchufar el ordenador.
    public func forceStop() {
        stopRequested = true
        setState(.stopping)
        Task { [weak self] in
            guard let self else { return }
            try? await self.qmp.quit()
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if let p = self.qemuProcess, p.isRunning {
                p.terminate()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if p.isRunning { kill(p.processIdentifier, SIGKILL) }
            }
        }
    }

    public func reset() async throws { try await qmp.systemReset() }

    /// Últimas líneas del registro de QEMU, para mensajes de error.
    public static func tail(of url: URL, lines: Int = 12) -> String {
        guard let data = try? Data(contentsOf: url) else { return "" }
        let text = String(decoding: data.suffix(8192), as: UTF8.self)
        return text.split(separator: "\n").suffix(lines).joined(separator: "\n")
    }
}

public enum VMRunnerError: LocalizedError {
    case startFailed(String, String)

    public var errorDescription: String? {
        switch self {
        case let .startFailed(reason, tail):
            let hint = QEMUErrorExplainer.explain(log: tail)
            let lastLine = tail.split(separator: "\n").last.map { String($0).replacingOccurrences(of: "qemu-system-aarch64: ", with: "") }
            var text = L10n.tr("error.runner.start %@", reason)
            if let lastLine, !lastLine.isEmpty { text += " " + L10n.tr("error.runner.qemuSaid %@", lastLine) }
            if let hint { text += " " + hint }
            return text
        }
    }
}

/// Traduce errores típicos de QEMU a explicaciones comprensibles.
public enum QEMUErrorExplainer {
    public static func explain(log: String) -> String? {
        let l = log.lowercased()
        if l.contains("tpm") {
            return L10n.tr("explain.tpm")
        }
        if l.contains("hvf") && (l.contains("operation not permitted") || l.contains("error")) {
            return L10n.tr("explain.hvf")
        }
        if l.contains("cannot allocate memory") || l.contains("failed to allocate") {
            return L10n.tr("explain.memory")
        }
        if l.contains("failed to get \"write\" lock") || l.contains("is another process using the image") {
            return L10n.tr("explain.lock")
        }
        if l.contains("could not open") && l.contains(".iso") {
            return L10n.tr("explain.iso")
        }
        if l.contains("failed to find romfile") || l.contains("could not load") && l.contains(".rom") {
            return L10n.tr("explain.rom")
        }
        if l.contains("coreaudio") {
            return L10n.tr("explain.audio")
        }
        return nil
    }
}
