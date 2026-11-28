// SPDX-License-Identifier: MIT
import AppKit
import Combine
import UniformTypeIdentifiers
import UmbralCore

/// Estado global: biblioteca de máquinas, selección y ventanas de consola.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    let library = VMLibrary()
    @Published private(set) var machines: [MachineController] = [] {
        didSet { observeMachines() }
    }
    /// Reenvía los cambios de cada máquina (encendida, apagada…) para que los
    /// menús se actualicen; si no, el menú Máquina mostraba un estado antiguo.
    private var machineObservers: [AnyCancellable] = []
    @Published var selection: UUID?
    @Published var showingWizard = false
    @Published var settingsFor: MachineController?
    @Published var snapshotsFor: MachineController?
    @Published var usbFor: MachineController?
    @Published var appsFor: MachineController?
    @Published var showingHelp = false
    @Published var pendingConfirmation: Confirmation?
    @Published var qemuProblem: String?

    private var consoles: [UUID: ConsoleWindowController] = [:]
    private let announcer = Announcer.shared

    struct Confirmation: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        let destructiveLabel: String
        let action: () -> Void
    }

    private init() {
        reload()
        observeMachines()
        checkQEMU()
        // Al despertar el Mac, Windows se pone en hora.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                for m in AppModel.shared.machines where m.isRunning { m.syncGuestTime() }
            }
        }
    }

    /// Enciende las máquinas marcadas «Iniciar al abrir Umbral».
    func startAutoStartMachines() {
        for m in machines where m.config.autoStart && !m.isActive
            && (m.config.installState == .installed || m.config.installState == .manual) {
            Task { await m.start() }
        }
    }

    var selected: MachineController? { machines.first { $0.id == selection } }

    private func observeMachines() {
        machineObservers = machines.map { machine in
            machine.objectWillChange
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.objectWillChange.send() }
        }
    }

    func reload() {
        let loaded = library.loadAll()
        var result: [MachineController] = []
        for (bundle, config) in loaded.machines {
            if let existing = machines.first(where: { $0.id == config.id }) {
                result.append(existing)
            } else {
                result.append(MachineController(bundle: bundle, config: config))
            }
        }
        machines = result
        if selection == nil || !machines.contains(where: { $0.id == selection }) {
            selection = machines.first?.id
        }
        for name in loaded.failures {
            announcer.say(L10n.tr("error.library.corrupt %@", name), kind: .warning)
        }
    }

    func checkQEMU() {
        do {
            _ = try QEMUTools.locate()
            qemuProblem = nil
        } catch {
            qemuProblem = error.localizedDescription
        }
    }

    func add(_ controller: MachineController) {
        machines.append(controller)
        selection = controller.id
    }

    // MARK: Consola

    func openConsole(for machine: MachineController) {
        if let existing = consoles[machine.id] {
            existing.showWindow(nil)
            existing.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let console = ConsoleWindowController(machine: machine)
        consoles[machine.id] = console
        machine.consoleWindow = console
        console.onClose = { [weak self] in self?.consoles[machine.id] = nil }
        console.showWindow(nil)
        console.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Abre la consola y le envía el teclado (menú Máquina).
    func captureKeyboard(for machine: MachineController) {
        openConsole(for: machine)
        consoles[machine.id]?.captureKeyboard()
    }

    /// Devuelve el teclado al Mac (también accesible desde el menú con VoiceOver).
    func releaseKeyboard(for machine: MachineController) {
        consoles[machine.id]?.captureView.release()
    }

    // MARK: Acciones de la biblioteca

    func confirmDelete(_ machine: MachineController) {
        guard !machine.isActive else {
            announcer.say(L10n.tr("announce.stopFirst"), kind: .warning)
            return
        }
        pendingConfirmation = Confirmation(
            title: L10n.tr("confirm.delete.title %@", machine.name),
            message: L10n.tr("confirm.delete.message"),
            destructiveLabel: L10n.tr("confirm.delete.button")) { [weak self] in
                guard let self else { return }
                do {
                    try self.library.delete(machine.bundle)
                    self.machines.removeAll { $0.id == machine.id }
                    self.selection = self.machines.first?.id
                    self.announcer.say(L10n.tr("announce.deleted %@", machine.name), kind: .success)
                } catch {
                    self.announcer.say(error.localizedDescription, kind: .error)
                }
            }
    }

    func confirmReset(_ machine: MachineController) {
        pendingConfirmation = Confirmation(
            title: L10n.tr("confirm.reset.title"),
            message: L10n.tr("confirm.reset.message"),
            destructiveLabel: L10n.tr("confirm.reset.button")) {
                Task { await machine.reset() }
            }
    }

    func confirmForceStop(_ machine: MachineController) {
        pendingConfirmation = Confirmation(
            title: L10n.tr("confirm.force.title"),
            message: L10n.tr("confirm.force.message"),
            destructiveLabel: L10n.tr("confirm.force.button")) {
                machine.forceStop()
            }
    }

    func clone(_ machine: MachineController) {
        guard !machine.isActive else {
            announcer.say(L10n.tr("announce.stopFirst"), kind: .warning)
            return
        }
        do {
            let newName = L10n.tr("clone.name %@", machine.name)
            let bundle = try library.clone(machine.bundle, newName: newName)
            let config = try bundle.loadConfiguration()
            add(MachineController(bundle: bundle, config: config))
            announcer.say(L10n.tr("announce.cloned %@", newName), kind: .success)
        } catch {
            announcer.say(error.localizedDescription, kind: .error)
        }
    }

    func showInFinder(_ machine: MachineController) {
        NSWorkspace.shared.activateFileViewerSelecting([machine.bundle.url])
    }

    func exportBackup(_ machine: MachineController) {
        guard !machine.isActive else {
            announcer.say(L10n.tr("announce.stopFirst"), kind: .warning)
            return
        }
        let panel = NSSavePanel()
        panel.title = L10n.tr("export.title")
        panel.nameFieldStringValue = VMLibrary.sanitizedFileName(machine.name) + ".zip"
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        announcer.say(L10n.tr("announce.exporting"))
        Task {
            do {
                try await library.export(machine.bundle, to: url)
                announcer.say(L10n.tr("announce.exported"), kind: .success)
            } catch {
                announcer.say(error.localizedDescription, kind: .error)
            }
        }
    }

    func importMachine() {
        let panel = NSOpenPanel()
        panel.title = L10n.tr("import.title")
        panel.message = L10n.tr("import.message")
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importMachine(from: url)
    }

    /// Abrir un archivo `.umbralvm` desde el Finder (doble clic): si ya está
    /// en la biblioteca se selecciona; si no, se importa (copia).
    func openFromFinder(_ url: URL) {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        if let m = machines.first(where: { $0.bundle.url.standardizedFileURL.resolvingSymlinksInPath().path == path }) {
            selection = m.id
            NSApp.activate(ignoringOtherApps: true)
            announcer.say(L10n.tr("announce.selected %@", m.name))
            return
        }
        importMachine(from: url)
    }

    func importMachine(from url: URL) {
        announcer.say(L10n.tr("announce.importing"))
        Task {
            do {
                let bundle: VMBundle
                if url.pathExtension.lowercased() == "zip" {
                    bundle = try await library.importArchive(url)
                } else {
                    bundle = try library.importBundle(from: url, move: false)
                }
                var config = try bundle.loadConfiguration()
                if config.installState != .installed { config.installState = .manual }
                try bundle.save(config)
                add(MachineController(bundle: bundle, config: config))
                announcer.say(L10n.tr("announce.imported %@", config.name), kind: .success)
            } catch {
                announcer.say(error.localizedDescription, kind: .error)
            }
        }
    }

    /// Cierra Umbral de forma segura: avisa si hay máquinas encendidas.
    func machinesRunning() -> [MachineController] { machines.filter { $0.isActive } }

    // MARK: Diagnóstico

    func saveDiagnostics() {
        let panel = NSSavePanel()
        panel.title = L10n.tr("diag.title")
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = "Umbral-diagnostico-\(stamp).zip"
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        Task {
            do {
                try await DiagnosticsExporter.export(machines: machines.map { ($0.bundle, $0.config) }, to: dest)
                announcer.say(L10n.tr("announce.diagSaved"), kind: .success)
            } catch {
                announcer.say(error.localizedDescription, kind: .error)
            }
        }
    }
}

/// Reúne los registros en un ZIP. No incluye discos, contraseñas ni el
/// medio de instalación; las rutas personales se sustituyen por "~".
enum DiagnosticsExporter {
    static func export(machines: [(VMBundle, VMConfiguration)], to dest: URL) async throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("Umbral-diagnostico-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }

        var summary = "Umbral \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "?")\n"
        summary += "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)\n"
        let host = HostResources.current()
        summary += "CPU \(host.cpuCount), RAM \(host.memoryMB) MB, libre \(host.freeDiskGB) GB, Apple Silicon \(host.isAppleSilicon)\n"
        if let tools = try? QEMUTools.locate() {
            let version = await tools.version()
            summary += "QEMU: \(version) (integrado: \(tools.isBundled)), swtpm: \(tools.swtpm != nil)\n"
        } else {
            summary += "QEMU: no encontrado\n"
        }
        try Log.redact(summary).write(to: temp.appendingPathComponent("resumen.txt"), atomically: true, encoding: .utf8)

        for name in ["umbral.log", "umbral.1.log"] {
            let src = Log.shared.fileURL.deletingLastPathComponent().appendingPathComponent(name)
            if let text = try? String(contentsOf: src, encoding: .utf8) {
                try Log.redact(text).write(to: temp.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
        }
        for (bundle, config) in machines {
            let dir = temp.appendingPathComponent(VMLibrary.sanitizedFileName(config.name), isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            var safe = config
            safe.bridgeToken = "(oculto)"
            safe.windowsUserName = "(oculto)"
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            enc.dateEncodingStrategy = .iso8601
            if let data = try? enc.encode(safe) {
                try Log.redact(String(decoding: data, as: UTF8.self)).write(to: dir.appendingPathComponent("config.json"), atomically: true, encoding: .utf8)
            }
            for log in [bundle.qemuLogURL, bundle.swtpmLogURL] {
                if let text = try? String(contentsOf: log, encoding: .utf8) {
                    try Log.redact(text).write(to: dir.appendingPathComponent(log.lastPathComponent), atomically: true, encoding: .utf8)
                }
            }
        }
        try? fm.removeItem(at: dest)
        try await Shell.runChecked("/usr/bin/ditto", ["-c", "-k", "--keepParent", temp.path, dest.path])
    }
}
