// SPDX-License-Identifier: MIT
import AppKit
import Vision
import Combine
import UmbralCore

/// Controla una máquina: arranque, parada, progreso de instalación,
/// puente con Windows (estado y portapapeles), disco de intercambio y
/// envío de teclas.
@MainActor
final class MachineController: ObservableObject, Identifiable {
    nonisolated let id: UUID
    let bundle: VMBundle
    @Published private(set) var config: VMConfiguration
    @Published private(set) var runState: RunState = .stopped
    @Published private(set) var installDetail: String = ""
    @Published private(set) var guestAgentConnected = false
    @Published private(set) var exchangeLocation: ExchangeDisk.Location
    @Published private(set) var busy: String?
    /// Aplicaciones del menú Inicio de Windows (se piden al agente).
    @Published private(set) var windowsApps: [WindowsApp] = []
    @Published private(set) var loadingApps = false

    private let announcer = Announcer.shared
    private let prefs = Preferences.shared
    private var runner: VMRunner?
    private var bridge: GuestBridgeServer?
    private let exchange: ExchangeDisk
    private var tools: QEMUTools?
    private var timers: [Timer] = []
    private var lastPasteboardCount = NSPasteboard.general.changeCount
    private var lastTextFromGuest: String?
    private var keyPump: KeyEventPump?
    private var installMonitor = InstallMonitor()
    weak var consoleWindow: ConsoleWindowController?

    init(bundle: VMBundle, config: VMConfiguration) {
        self.id = config.id
        self.bundle = bundle
        self.config = config
        let exchangeDisk = ExchangeDisk(bundle: bundle)
        self.exchange = exchangeDisk
        self.exchangeLocation = exchangeDisk.location
    }

    var name: String { config.name }
    var qmp: QMPClient? { runner?.qmp }
    var isRunning: Bool { runState == .running }
    var isActive: Bool { runState.isActive }

    /// Texto que VoiceOver lee en la lista de máquinas.
    var accessibilitySummary: String {
        var parts = [config.name, runState.localizedName, config.resourceSummary]
        if config.installState == .installing || config.installState == .pendingInstall {
            parts.append(L10n.tr("vm.installPending"))
        }
        return parts.joined(separator: ", ")
    }

    func update(_ mutate: (inout VMConfiguration) -> Void) {
        var c = config
        mutate(&c)
        do {
            try bundle.save(c)
            config = c
        } catch {
            announcer.say(L10n.tr("error.saveConfig %@", error.localizedDescription), kind: .error)
        }
    }

    // MARK: Arranque

    func start() async {
        guard !runState.isActive else { return }
        busy = L10n.tr("busy.starting")
        defer { busy = nil }
        do {
            let tools = try QEMUTools.locate()
            self.tools = tools
            // El puerto se fija al crear la máquina porque Windows lo guarda
            // en su configuración; solo se asigna aquí en máquinas importadas.
            if config.bridgePort == 0 { update { $0.bridgePort = GuestBridgeServer.choosePort() } }

            let media = try await prepareMedia()
            startBridge()

            let runner = VMRunner(bundle: bundle, config: config, tools: tools)
            runner.onEvent = { [weak self] event in
                Task { @MainActor in self?.handle(event) }
            }
            self.runner = runner
            announcer.say(L10n.tr("announce.starting %@", config.name))
            try await runner.start(config: config, media: media)
            keyPump = KeyEventPump(qmp: runner.qmp)

            if config.installState == .pendingInstall {
                update { $0.installState = .installing }
                installMonitor = InstallMonitor()
                installMonitor.startedAt = Date()
                // El cargador de la ISO pide "pulsar una tecla para arrancar
                // desde el CD". Solo en este primer arranque, se pulsa Intro
                // varias veces durante unos segundos.
                pressKeyToBootFromCD()
                announcer.say(L10n.tr("announce.installStarted"), kind: .success)
            } else if config.installState == .installing {
                // Si la instalación se interrumpió antes de que Windows pudiera
                // arrancar desde el disco, el firmware vuelve a la ISO y
                // también hace falta pulsar la tecla.
                installMonitor = InstallMonitor()
                installMonitor.startedAt = Date()
                pressKeyToBootFromCD()
                announcer.say(L10n.tr("announce.installContinues"))
            } else {
                announcer.say(L10n.tr("announce.started %@", config.name), kind: .success)
                if config.rollbackMode && config.installState == .installed {
                    announcer.say(L10n.tr("announce.rollbackActive"), kind: .warning)
                }
            }
            startTimers()
            consoleWindow?.machineStarted()
            warnIfLowDiskSpace()
            // Durante la instalación no hace falta la consola: no se abre
            // para no quitar el foco al usuario.
            let installedNow = config.installState == .installed || config.installState == .manual
            if prefs.openConsoleOnStart && installedNow && config.displayMode == .umbralConsole {
                AppModel.shared.openConsole(for: self)
            }
        } catch {
            stopBridge()
            announcer.say(error.localizedDescription, kind: .error)
            runState = .failed(error.localizedDescription)
        }
    }

    /// Medios que se conectan según la fase de instalación.
    private func prepareMedia() async throws -> BootMedia {
        switch config.installState {
        case .pendingInstall, .installing:
            guard let path = config.installerISOPath, FileManager.default.fileExists(atPath: path) else {
                throw MachineError.installerMissing
            }
            guard FileManager.default.fileExists(atPath: bundle.unattendISOURL.path) else {
                throw MachineError.unattendMissing
            }
            let virtio = AppModel.shared.library.cacheURL.appendingPathComponent(VirtioDownloader.fileName)
            return BootMedia(windowsISO: URL(fileURLWithPath: path),
                             unattendISO: bundle.unattendISOURL,
                             virtioISO: FileManager.default.fileExists(atPath: virtio.path) ? virtio : nil)
        case .installed, .manual:
            return BootMedia()
        }
    }

    private func pressKeyToBootFromCD() {
        guard let qmp else { return }
        Task {
            // El cargador de la ISO espera unos segundos a que se pulse una
            // tecla; si no, el firmware abre la consola UEFI y la instalación
            // no empieza. Se pulsa la flecha abajo (y no Intro ni Espacio):
            // cuenta como tecla para el cargador, pero en el programa de
            // instalación no activa el botón «Cancelar», que tiene el foco.
            for _ in 0..<50 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                if self.installMonitor.resets > 0 || !self.isRunning { break }
                try? await qmp.sendKeys(["down"], holdMs: 50)
            }
        }
    }

    // MARK: Control

    func pause() async {
        do { try await runner?.pause(); announcer.say(L10n.tr("announce.paused")) }
        catch { announcer.say(error.localizedDescription, kind: .error) }
    }

    func resume() async {
        do {
            try await runner?.resume()
            announcer.say(L10n.tr("announce.resumed"))
            syncGuestTime()
        }
        catch { announcer.say(error.localizedDescription, kind: .error) }
    }

    func shutdown() async {
        do {
            try await runner?.requestShutdown()
            announcer.say(L10n.tr("announce.shuttingDown"))
            // Si Windows no responde en 2 minutos, se avisa.
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 120_000_000_000)
                guard let self, self.runState == .stopping else { return }
                self.announcer.say(L10n.tr("announce.shutdownSlow"), kind: .warning)
            }
        } catch { announcer.say(error.localizedDescription, kind: .error) }
    }

    func forceStop() {
        runner?.forceStop()
        announcer.say(L10n.tr("announce.forceStopping"), kind: .warning)
    }

    func reset() async {
        do { try await runner?.reset(); announcer.say(L10n.tr("announce.reset"), kind: .warning) }
        catch { announcer.say(error.localizedDescription, kind: .error) }
    }

    func sendCtrlAltDelete() async {
        do { try await qmp?.sendKeys(["ctrl", "alt", "delete"]); announcer.say(L10n.tr("announce.cad")) }
        catch { announcer.say(error.localizedDescription, kind: .error) }
    }

    /// Envía un atajo de los lectores de pantalla de Windows.
    func sendCombo(_ keys: [String], announce: String) async {
        do { try await qmp?.sendKeys(keys); announcer.say(announce) }
        catch { announcer.say(error.localizedDescription, kind: .error) }
    }

    /// Escribe el texto del portapapeles del Mac pulsando teclas.
    func typeClipboard() async {
        guard let qmp, let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            announcer.say(L10n.tr("announce.clipboardEmpty"), kind: .warning)
            return
        }
        let limited = String(text.prefix(4000))
        let plan = TextTyper.plan(limited, layout: .from(tag: config.keyboardLayout))
        announcer.say(L10n.tr("announce.typing %ld", limited.count))
        for stroke in plan.strokes {
            try? await qmp.sendKeys(stroke.keys, holdMs: 30)
        }
        if plan.unsupported > 0 {
            announcer.say(L10n.tr("announce.typingSkipped %ld", plan.unsupported), kind: .warning)
        } else {
            announcer.say(L10n.tr("announce.typingDone"), kind: .success)
        }
    }

    /// Teclas de la consola (en orden estricto).
    func sendKey(qcode: String, down: Bool) {
        keyPump?.send(qcode: qcode, down: down)
    }

    func releaseAllKeys() {
        keyPump?.releaseAll()
    }

    // MARK: Eventos del ejecutor

    private func handle(_ event: RunnerEvent) {
        switch event {
        case let .stateChanged(s):
            runState = s
            if !s.isActive { machineDidStop() }
        case let .guestReset(count):
            installMonitor.resets = count
            if config.installState == .installing {
                announcer.say(L10n.tr("announce.installReboot %ld", count))
            } else {
                announcer.say(L10n.tr("announce.guestRestarted"))
            }
        case .guestShutdown:
            announcer.say(L10n.tr("announce.guestShutdown"))
        case let .processExited(status, unexpected, tail):
            if unexpected {
                let hint = QEMUErrorExplainer.explain(log: tail) ?? L10n.tr("explain.generic")
                announcer.say(L10n.tr("announce.crashed %ld", Int(status)) + " " + hint, kind: .error)
            } else {
                announcer.say(L10n.tr("announce.stopped %@", config.name), kind: .success)
                takeAutomaticSnapshot()
            }
        case let .diagnostic(text):
            announcer.say(text, kind: .warning)
        case .tpmRejected:
            update { $0.tpmEnabled = false }
            announcer.say(L10n.tr("diag.tpmRejected"), kind: .warning)
        }
    }

    /// Instantánea automática tras un apagado normal (si está activada).
    private func takeAutomaticSnapshot() {
        guard config.autoSnapshotsKeep > 0, config.installState == .installed,
              !config.rollbackMode, let tools else { return }
        let keep = config.autoSnapshotsKeep
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        let name = L10n.tr("snapshot.autoName %@", f.string(from: Date()))
        let bundle = self.bundle
        Task { [weak self] in
            // Se espera a que QEMU suelte el disco.
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            do {
                try await SnapshotManager(bundle: bundle, tools: tools)
                    .createAutomatic(name: name, keep: keep)
                self?.announcer.say(L10n.tr("snapshot.autoDone"), kind: .success)
            } catch {
                self?.announcer.say(L10n.tr("snapshot.autoFailed %@", ErrorDescriber.describe(error)), kind: .warning)
            }
        }
    }

    private func machineDidStop() {
        timers.forEach { $0.invalidate() }
        timers.removeAll()
        stopBridge()
        keyPump = nil
        exchange.machineStopped()
        exchangeLocation = exchange.location
        consoleWindow?.machineStopped()
        Task { await KeyboardRemapper.shared.deactivate() }
    }

    // MARK: Puente con Windows

    private func startBridge() {
        guard config.bridgePort != 0 else { return }
        let server = GuestBridgeServer(port: config.bridgePort, token: config.bridgeToken)
        server.onStatus = { [weak self] status in Task { @MainActor in self?.guestStatus(status) } }
        server.onClipboard = { [weak self] text in Task { @MainActor in self?.clipboardFromGuest(text) } }
        server.onFirstContact = { [weak self] in Task { @MainActor in self?.guestAgentConnected = true } }
        server.agentVersion = GuestScripts.agentVersion
        server.agentScript = GuestScripts.encode(GuestScripts.agent)
        server.incomingDirectory = Self.downloadsDirectory
        server.onFileDelivered = { [weak self] file in Task { @MainActor in self?.fileDelivered(file) } }
        server.onFileReceived = { [weak self] url, name, action in
            Task { @MainActor in self?.fileFromGuest(url, name: name, action: action) }
        }
        server.onApps = { [weak self] apps in Task { @MainActor in self?.appsArrived(apps) } }
        server.onOpenURL = { [weak self] url in Task { @MainActor in self?.openURLFromGuest(url) } }
        do {
            try server.start()
            bridge = server
            if config.pendingPartitionExtend { server.enqueue(command: "extend-c") }
        } catch {
            Log.error("No se pudo iniciar el puente: \(error)")
            announcer.say(L10n.tr("error.bridge %@", error.localizedDescription), kind: .warning)
        }
    }

    private func stopBridge() {
        bridge?.stop()
        bridge = nil
        guestAgentConnected = false
    }

    private func guestStatus(_ status: GuestStatus) {
        let kind: Announcer.Kind
        switch status {
        case .ready, .nvdaReady, .partitionExtended: kind = .success
        case .nvdaFailed, .nvdaBadSignature, .partitionFailed, .sendFailed, .noLink, .runFailed: kind = .warning
        default: kind = .info
        }
        let quiet: Bool = status == .timeSynced || (status == .agentStarted && config.installState == .installed)
        if !quiet {
            announcer.say(status.announcement, kind: kind)
        }
        switch status {
        case .ready:
            update { $0.installState = .installed }
            // El medio de instalación contiene la contraseña: se borra.
            UnattendMediaBuilder.remove(from: bundle)
            installDetail = ""
        case .partitionExtended, .partitionNoChange:
            update { $0.pendingPartitionExtend = false }
        case .driversInstalled:
            installDetail = status.announcement
        default:
            break
        }
    }

    // MARK: Archivos entre el Mac y Windows

    /// Carpeta Descargas del usuario (donde llegan los archivos de Windows).
    static var downloadsDirectory: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    }

    /// Envía archivos o carpetas del Mac a Windows. Las carpetas se comprimen
    /// en ZIP. Windows los guarda en el Escritorio, carpeta «Desde el Mac».
    func sendFilesToWindows(_ urls: [URL]) {
        guard config.fileSharing else {
            announcer.say(L10n.tr("files.disabled"), kind: .warning); return
        }
        guard isRunning, let bridge, guestAgentConnected else {
            announcer.say(L10n.tr("files.noAgent"), kind: .warning); return
        }
        Task { [weak self] in
            // Comprimir carpetas puede tardar: se hace fuera del hilo principal.
            let files = await Task.detached(priority: .userInitiated) {
                urls.compactMap { MachineController.prepareOutgoing($0) }
            }.value
            guard let self else { return }
            guard !files.isEmpty else {
                self.announcer.say(L10n.tr("files.nothing"), kind: .warning); return
            }
            bridge.enqueue(files: files)
            if files.count == 1 {
                self.announcer.say(L10n.tr("files.sending %@", files[0].name))
            } else {
                self.announcer.say(L10n.tr("files.sendingMany %ld", files.count))
            }
        }
    }

    nonisolated static func prepareOutgoing(_ url: URL) -> OutgoingFile? {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return nil }
        if isDir.boolValue {
            let zip = FileManager.default.temporaryDirectory
                .appendingPathComponent("umbral-\(UUID().uuidString).zip")
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", url.path, zip.path]
            do { try p.run(); p.waitUntilExit() } catch { return nil }
            guard p.terminationStatus == 0 else { return nil }
            let size = (try? FileManager.default.attributesOfItem(atPath: zip.path)[.size] as? Int64) ?? 0
            return OutgoingFile(url: zip, name: url.lastPathComponent + ".zip", size: size, isTemporary: true)
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
        return OutgoingFile(url: url, name: url.lastPathComponent, size: size, isTemporary: false)
    }

    /// Envía un instalador (.exe, .msi, .msix…) a Windows y lo abre allí. El
    /// instalador funciona con el lector de pantalla de Windows.
    func chooseInstallerToRun() {
        guard isRunning, let bridge, guestAgentConnected else {
            announcer.say(L10n.tr("files.noAgent"), kind: .warning); return
        }
        let panel = NSOpenPanel()
        panel.title = L10n.tr("install.panelTitle")
        panel.message = L10n.tr("install.panelMessage")
        panel.prompt = L10n.tr("install.panelPrompt")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let ext = url.pathExtension.lowercased()
        guard ["exe", "msi", "msix", "msixbundle", "appx", "appxbundle"].contains(ext) else {
            announcer.say(L10n.tr("install.notInstaller"), kind: .warning); return
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
        bridge.enqueue(files: [OutgoingFile(url: url, name: url.lastPathComponent, size: size,
                                            isTemporary: false, runAfterReceiving: true)])
        announcer.say(L10n.tr("install.sending %@", url.lastPathComponent))
    }

    /// Abre el panel para elegir archivos y enviarlos a Windows.
    func chooseFilesToSend() {
        let panel = NSOpenPanel()
        panel.title = L10n.tr("files.panelTitle")
        panel.message = L10n.tr("files.panelMessage")
        panel.prompt = L10n.tr("files.panelPrompt")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        if panel.runModal() == .OK { sendFilesToWindows(panel.urls) }
    }

    private func fileDelivered(_ file: OutgoingFile) {
        if file.runAfterReceiving {
            announcer.say(L10n.tr("install.opened %@", file.name), kind: .success)
        } else {
            announcer.say(L10n.tr("files.delivered %@", file.name), kind: .success)
        }
    }

    private func fileFromGuest(_ tmp: URL, name: String, action: IncomingAction) {
        let fm = FileManager.default
        if action == .print {
            printFromGuest(tmp, name: name)
            return
        }
        if action == .clipboard {
            imageFromGuest(tmp)
            return
        }
        // Un acceso directo de Internet (.url) se abre en el navegador del Mac.
        if action == .open, (name as NSString).pathExtension.lowercased() == "url",
           let text = (try? String(contentsOf: tmp, encoding: .utf8)) ?? (try? String(contentsOf: tmp, encoding: .isoLatin1)),
           let line = text.components(separatedBy: .newlines).first(where: { $0.uppercased().hasPrefix("URL=") }),
           let url = GuestBridgeServer.safeURL(String(line.dropFirst(4))) {
            try? fm.removeItem(at: tmp)
            openURLFromGuest(url)
            return
        }
        let dir = Self.downloadsDirectory
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        var target = dir.appendingPathComponent(name)
        var n = 2
        while fm.fileExists(atPath: target.path) {
            target = dir.appendingPathComponent(ext.isEmpty ? "\(stem) (\(n))" : "\(stem) (\(n)).\(ext)")
            n += 1
        }
        do {
            try fm.moveItem(at: tmp, to: target)
        } catch {
            try? fm.removeItem(at: tmp)
            announcer.say(L10n.tr("files.receiveFailed %@", ErrorDescriber.describe(error)), kind: .error)
            return
        }
        announcer.say(L10n.tr("files.received %@", target.lastPathComponent), kind: .success)
        if action == .open { NSWorkspace.shared.open(target) }
    }

    /// Imprime en la impresora predeterminada del Mac (sistema de impresión
    /// CUPS de macOS) y borra la copia temporal.
    private func printFromGuest(_ tmp: URL, name: String) {
        let ext = (name as NSString).pathExtension
        let named = tmp.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + (ext.isEmpty ? "" : "." + ext))
        try? FileManager.default.moveItem(at: tmp, to: named)
        Task { [weak self] in
            defer { try? FileManager.default.removeItem(at: named) }
            let r = try? await Shell.run("/usr/bin/lp", ["-t", name, named.path])
            guard let self else { return }
            if r?.succeeded == true {
                self.announcer.say(L10n.tr("print.sent %@", name), kind: .success)
            } else {
                let detail = (r?.stderr ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                self.announcer.say(L10n.tr("print.failed %@", detail.isEmpty ? name : detail), kind: .error)
            }
        }
    }

    private func openURLFromGuest(_ url: URL) {
        NSWorkspace.shared.open(url)
        announcer.say(L10n.tr("link.opening %@", url.host ?? url.absoluteString))
    }

    /// Imagen copiada en Windows → portapapeles del Mac.
    private func imageFromGuest(_ tmp: URL) {
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard config.clipboardSharing, let png = try? Data(contentsOf: tmp), NSImage(data: png) != nil else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(png, forType: .png)
        if let tiff = NSImage(data: png)?.tiffRepresentation { pb.setData(tiff, forType: .tiff) }
        lastPasteboardCount = pb.changeCount
        lastTextFromGuest = nil
        if prefs.announceClipboard { announcer.say(L10n.tr("announce.imageFromWindows")) }
    }

    // MARK: Aplicaciones de Windows

    /// Pide a Windows la lista de aplicaciones del menú Inicio.
    func requestWindowsApps() {
        guard isRunning, let bridge, guestAgentConnected else {
            announcer.say(L10n.tr("apps.noAgent"), kind: .warning); return
        }
        loadingApps = true
        bridge.enqueue(command: "list-apps")
        announcer.say(L10n.tr("apps.loading"))
        // Agentes anteriores a la versión 3 no responden: se avisa.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard let self, self.loadingApps else { return }
            self.loadingApps = false
            self.announcer.say(L10n.tr("apps.timeout"), kind: .warning)
        }
    }

    private func appsArrived(_ apps: [WindowsApp]) {
        windowsApps = apps
        loadingApps = false
        announcer.say(L10n.tr("apps.loaded %ld", apps.count))
    }

    func launchWindowsApp(_ app: WindowsApp) {
        guard let bridge, guestAgentConnected else {
            announcer.say(L10n.tr("apps.noAgent"), kind: .warning); return
        }
        bridge.enqueue(command: "launch:" + Data(app.appID.utf8).base64EncodedString())
        announcer.say(L10n.tr("apps.launching %@", app.name))
    }

    // MARK: Leer la pantalla (reconocimiento de texto)

    /// Lee en voz alta el texto que aparece en la pantalla de Windows, con el
    /// reconocimiento de texto de macOS. Sirve cuando el lector de pantalla de
    /// Windows no habla (arranque, errores, pantallas de instalación…).
    func readScreen() {
        guard isRunning else {
            announcer.say(L10n.tr("announce.needsRunning"), kind: .warning); return
        }
        announcer.say(L10n.tr("ocr.reading"))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("umbral-ocr-\(UUID().uuidString).png")
        Task { [weak self] in
            guard let self else { return }
            defer { try? FileManager.default.removeItem(at: url) }
            do {
                try await self.screenshot(to: url)
                let text = try await Task.detached(priority: .userInitiated) {
                    try MachineController.recognizeText(in: url)
                }.value
                if text.isEmpty {
                    self.announcer.say(L10n.tr("ocr.empty"))
                } else {
                    self.lastScreenText = text
                    self.announcer.say(text)
                }
            } catch {
                self.announcer.say(L10n.tr("ocr.failed %@", ErrorDescriber.describe(error)), kind: .error)
            }
        }
    }

    /// Último texto leído de la pantalla (se puede copiar al portapapeles del Mac).
    @Published private(set) var lastScreenText = ""

    func copyScreenText() {
        guard !lastScreenText.isEmpty else {
            announcer.say(L10n.tr("ocr.nothingToCopy"), kind: .warning); return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lastScreenText, forType: .string)
        announcer.say(L10n.tr("ocr.copied"), kind: .success)
    }

    nonisolated static func recognizeText(in url: URL) throws -> String {
        guard let image = NSImage(contentsOf: url),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return "" }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["es-ES", "en-US"]
        try VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
    }

    // MARK: Espacio en disco

    /// Avisa si queda poco espacio libre en el disco del Mac: el disco de
    /// Windows crece al usarlo y, sin espacio, Windows se detiene de golpe.
    func warnIfLowDiskSpace() {
        let values = try? bundle.url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let free = values?.volumeAvailableCapacityForImportantUsage else { return }
        let gb = Double(free) / 1_000_000_000
        if gb < 10 {
            announcer.say(L10n.tr("disk.low %@", String(format: "%.1f", locale: Locale.current, gb)), kind: .warning)
        }
    }

    // MARK: Hora

    /// Pone Windows en hora con el Mac (tras reanudar o al despertar el Mac).
    func syncGuestTime() {
        let ms = Int64(Date().timeIntervalSince1970 * 1000)
        bridge?.enqueue(command: "set-time:\(ms)")
    }

    private func clipboardFromGuest(_ text: String) {
        guard config.clipboardSharing else { return }
        lastTextFromGuest = text
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        lastPasteboardCount = pb.changeCount
        if prefs.announceClipboard { announcer.say(L10n.tr("announce.clipFromWindows")) }
    }

    private func pollPasteboard() {
        guard config.clipboardSharing, let bridge else { return }
        let pb = NSPasteboard.general
        guard pb.changeCount != lastPasteboardCount else { return }
        lastPasteboardCount = pb.changeCount
        // Contenido marcado como confidencial (p. ej. gestores de contraseñas): no se comparte.
        if pb.types?.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) == true { return }
        if let text = pb.string(forType: .string) {
            guard text != lastTextFromGuest else { return }
            bridge.publishClipboard(text)
            return
        }
        // Imagen (captura de pantalla, foto copiada…): se envía como PNG.
        if let png = Self.pngFromPasteboard(pb), png.count <= 32 * 1024 * 1024 {
            bridge.publishImage(png)
        }
    }

    private static func pngFromPasteboard(_ pb: NSPasteboard) -> Data? {
        if let png = pb.data(forType: .png) { return png }
        guard let tiff = pb.data(forType: .tiff), let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    // MARK: Temporizadores

    private func startTimers() {
        let clip = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollPasteboard() }
        }
        let monitor = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkInstallProgress() }
        }
        timers = [clip, monitor]
    }

    private func checkInstallProgress() {
        guard config.installState == .installing, runState == .running else { return }
        let bytes = bundle.diskAllocatedBytes()
        if let message = installMonitor.update(diskBytes: bytes, now: Date()) {
            installDetail = message.text
            announcer.say(message.text, kind: message.warning ? .warning : .progress)
        }
    }

    /// Lee en voz alta el estado actual (atajo ⌥⌘I).
    func announceStatus() {
        var parts = [config.name, runState.localizedName]
        if config.installState == .installing {
            parts.append(installDetail.isEmpty ? L10n.tr("vm.installing") : installDetail)
        }
        if isRunning {
            parts.append(guestAgentConnected ? L10n.tr("vm.agentConnected") : L10n.tr("vm.agentNotConnected"))
        }
        if config.rollbackMode && isActive { parts.append(L10n.tr("vm.rollbackOn")) }
        guard isActive, let pid = runner?.processIdentifier else {
            announcer.say(parts.joined(separator: ". ")); return
        }
        // Uso de recursos del Mac (como el monitor de recursos de Parallels).
        let base = parts
        Task { [weak self] in
            var all = base
            let r = try? await Shell.run("/bin/ps", ["-o", "%cpu=,rss=", "-p", String(pid)])
            let cols = (r?.stdout ?? "").split(whereSeparator: { $0 == " " || $0 == "\n" })
            // ps escribe los decimales con coma en algunos idiomas.
            if cols.count >= 2, let cpu = Double(cols[0].replacingOccurrences(of: ",", with: ".")),
               let rssKB = Double(cols[1].replacingOccurrences(of: ",", with: ".")) {
                all.append(L10n.tr("vm.usage %ld %@", Int(cpu.rounded()),
                                   String(format: "%.1f", locale: Locale.current, rssKB / 1_048_576)))
            }
            self?.announcer.say(all.joined(separator: ". "))
        }
    }

    // MARK: Disco de intercambio

    func createExchangeDisk() async {
        busy = L10n.tr("busy.exchangeCreate")
        defer { busy = nil }
        do {
            try await exchange.create(sizeGB: config.exchangeDiskGB)
            exchangeLocation = exchange.location
            announcer.say(L10n.tr("announce.exchangeCreated"), kind: .success)
        } catch { announcer.say(error.localizedDescription, kind: .error) }
    }

    func exchangeToMac() async {
        busy = L10n.tr("busy.exchangeMove")
        defer { busy = nil }
        do {
            let url = try await exchange.moveToMac(qmp: isActive ? qmp : nil)
            exchangeLocation = exchange.location
            NSWorkspace.shared.open(url)
            announcer.say(L10n.tr("announce.exchangeOnMac"), kind: .success)
        } catch { announcer.say(error.localizedDescription, kind: .error) }
    }

    func exchangeToWindows() async {
        guard let qmp, isRunning else {
            announcer.say(L10n.tr("announce.needsRunning"), kind: .warning)
            return
        }
        busy = L10n.tr("busy.exchangeMove")
        defer { busy = nil }
        do {
            try await exchange.moveToWindows(qmp: qmp)
            exchangeLocation = exchange.location
            announcer.say(L10n.tr("announce.exchangeInWindows"), kind: .success)
        } catch { announcer.say(error.localizedDescription, kind: .error) }
    }

    // MARK: USB (experimental)

    func attachUSB(_ device: USBDevice) async {
        guard let qmp, isRunning else { return }
        do {
            try await qmp.attachUSBHost(id: "usb\(device.vendorID)x\(device.productID)", vendorID: device.vendorID, productID: device.productID)
            announcer.say(L10n.tr("announce.usbAttached %@", device.spokenDescription), kind: .success)
        } catch {
            announcer.say(L10n.tr("announce.usbFailed %@", error.localizedDescription), kind: .error)
        }
    }

    func detachUSB(_ device: USBDevice) async {
        guard let qmp else { return }
        do {
            try await qmp.detachDevice(id: "usb\(device.vendorID)x\(device.productID)")
            announcer.say(L10n.tr("announce.usbDetached %@", device.spokenDescription))
        } catch { announcer.say(error.localizedDescription, kind: .error) }
    }

    // MARK: Disco

    func resizeDisk(toGB gb: Int) async {
        guard !isActive, gb > config.diskGB, let tools = try? QEMUTools.locate() else { return }
        busy = L10n.tr("busy.resizing")
        defer { busy = nil }
        do {
            try await SnapshotManager(bundle: bundle, tools: tools).resizeDisk(toGB: gb)
            update {
                $0.diskGB = gb
                $0.pendingPartitionExtend = true
            }
            announcer.say(L10n.tr("announce.diskResized %ld", gb), kind: .success)
        } catch { announcer.say(error.localizedDescription, kind: .error) }
    }

    func screenshot(to url: URL) async throws {
        guard let qmp else { throw QMPError.notConnected }
        try await qmp.screendump(to: url)
    }
}

enum MachineError: LocalizedError {
    case installerMissing
    case unattendMissing

    var errorDescription: String? {
        switch self {
        case .installerMissing: return L10n.tr("error.installerMissing")
        case .unattendMissing: return L10n.tr("error.unattendMissing")
        }
    }
}

/// Sigue el progreso de Windows Setup a partir del crecimiento del disco
/// y avisa si no hay cambios durante mucho tiempo.
struct InstallMonitor {
    var startedAt = Date()
    var resets = 0
    private var lastBytes: Int64 = 0
    private var lastAnnouncedGB = 0
    private var lastChange = Date()
    private var stallWarned = false

    struct Message { var text: String; var warning: Bool }

    mutating func update(diskBytes: Int64, now: Date) -> Message? {
        let gb = Int(diskBytes / 1_000_000_000)
        if diskBytes > lastBytes + 50_000_000 {
            lastBytes = diskBytes
            lastChange = now
            stallWarned = false
        }
        if gb >= lastAnnouncedGB + 2 {
            lastAnnouncedGB = gb
            let minutes = Int(now.timeIntervalSince(startedAt) / 60)
            return Message(text: L10n.tr("announce.installProgress %ld %ld", gb, minutes), warning: false)
        }
        if !stallWarned, now.timeIntervalSince(lastChange) > 25 * 60 {
            stallWarned = true
            return Message(text: L10n.tr("announce.installStalled"), warning: true)
        }
        return nil
    }
}

/// Envía las pulsaciones a QEMU estrictamente en orden y lleva la cuenta
/// de las teclas pulsadas para poder soltarlas todas al liberar el teclado.
final class KeyEventPump: @unchecked Sendable {
    private let continuation: AsyncStream<(String, Bool)>.Continuation
    private var pressed = Set<String>()
    private let lock = NSLock()

    init(qmp: QMPClient) {
        var cont: AsyncStream<(String, Bool)>.Continuation!
        let stream = AsyncStream<(String, Bool)> { cont = $0 }
        continuation = cont
        Task.detached {
            for await (code, down) in stream {
                try? await qmp.keyEvent(qcode: code, down: down)
            }
        }
    }

    deinit { continuation.finish() }

    func send(qcode: String, down: Bool) {
        lock.lock()
        if down { pressed.insert(qcode) } else { pressed.remove(qcode) }
        lock.unlock()
        continuation.yield((qcode, down))
    }

    func releaseAll() {
        lock.lock()
        let keys = pressed
        pressed.removeAll()
        lock.unlock()
        for k in keys { continuation.yield((k, false)) }
    }
}
