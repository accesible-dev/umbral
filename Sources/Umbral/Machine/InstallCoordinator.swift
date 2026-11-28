// SPDX-License-Identifier: MIT
import AppKit
import Combine
import UmbralCore

/// Prepara una máquina nueva: descarga y comprueba Windows y los
/// controladores, crea el disco, genera el medio desatendido y arranca.
@MainActor
final class InstallCoordinator: ObservableObject {
    enum Source: Equatable {
        case download(WindowsLanguage)
        case localISO(URL)
    }

    enum StepState: Equatable { case pending, running, done, failed, skipped }

    struct Step: Identifiable, Equatable {
        let id: Int
        let title: String
        var state: StepState = .pending
        var detail: String = ""
    }

    @Published private(set) var steps: [Step] = []
    @Published private(set) var fraction: Double = 0
    @Published private(set) var finished = false
    @Published private(set) var failure: String?
    @Published private(set) var canOpenMicrosoftPage = false

    private let announcer = Announcer.shared
    private let prefs = Preferences.shared
    private var downloader: FileDownloader?
    private var cancelled = false
    private var lastAnnouncedPercent = -1

    init() {
        steps = [
            Step(id: 0, title: L10n.tr("install.step.space")),
            Step(id: 1, title: L10n.tr("install.step.windows")),
            Step(id: 2, title: L10n.tr("install.step.verify")),
            Step(id: 3, title: L10n.tr("install.step.drivers")),
            Step(id: 4, title: L10n.tr("install.step.create")),
            Step(id: 5, title: L10n.tr("install.step.unattend")),
            Step(id: 6, title: L10n.tr("install.step.start"))
        ]
    }

    func cancel() {
        cancelled = true
        downloader?.cancel()
        announcer.say(L10n.tr("install.cancelled"), kind: .warning)
    }

    private func set(_ index: Int, _ state: StepState, _ detail: String = "") {
        steps[index].state = state
        steps[index].detail = detail
        switch state {
        case .running: announcer.say(steps[index].title)
        case .failed: break
        default: break
        }
    }

    private func reportProgress(_ p: DownloadProgress, label: String) {
        fraction = p.fraction
        let percent = Int(p.fraction * 100)
        let step = max(1, prefs.announceProgressEvery)
        var detail = L10n.tr("progress.percent %ld", percent)
        if let remaining = p.remainingSeconds {
            detail += ", " + L10n.tr("progress.remaining %ld", Int(remaining / 60) + 1)
        }
        if let idx = steps.firstIndex(where: { $0.state == .running }) { steps[idx].detail = detail }
        if percent / step > lastAnnouncedPercent / step || lastAnnouncedPercent < 0 {
            lastAnnouncedPercent = percent
            announcer.say("\(label) \(detail)", kind: .progress)
        }
    }

    private func checkCancelled() throws {
        if cancelled { throw DownloadError.cancelled }
    }

    /// Ejecuta todo el proceso. `account` contiene la contraseña: solo se
    /// usa para generar el medio de instalación y no se guarda.
    func run(config initial: VMConfiguration, account: WindowsAccount, source: Source, model: AppModel) async {
        var config = initial
        failure = nil
        canOpenMicrosoftPage = false
        let library = model.library
        var currentStep = 0
        do {
            let tools = try QEMUTools.locate()

            // 0. Espacio
            set(0, .running)
            let host = HostResources.current(storageURL: library.rootURL)
            var needed = ResourceAdvisor.minimumFreeGBForInstall
            if case .download = source { needed += 8 }
            if host.freeDiskGB > 0 && host.freeDiskGB < needed {
                throw DownloadError.insufficientSpace(neededGB: needed, freeGB: host.freeDiskGB)
            }
            set(0, .done, L10n.tr("install.freeSpace %ld", host.freeDiskGB))

            // 1. Windows
            currentStep = 1
            set(1, .running)
            let isoURL: URL
            var expectedHash: String?
            switch source {
            case let .localISO(url):
                isoURL = url
                set(1, .skipped, url.lastPathComponent)
            case let .download(language):
                let link: WindowsDownloadLink
                do {
                    link = try await WindowsDownloader().resolveLink(language: language)
                } catch {
                    canOpenMicrosoftPage = true
                    throw error
                }
                expectedHash = link.expectedSHA256
                let dir = library.cacheURL.appendingPathComponent("Windows", isDirectory: true)
                isoURL = dir.appendingPathComponent(VMLibrary.sanitizedFileName(link.fileName))
                if FileManager.default.fileExists(atPath: isoURL.path) {
                    set(1, .done, L10n.tr("install.cached"))
                } else {
                    lastAnnouncedPercent = -1
                    let d = FileDownloader()
                    downloader = d
                    let label = L10n.tr("install.downloadingWindows")
                    _ = try await d.download(link.url, to: isoURL) { [weak self] p in
                        Task { @MainActor in self?.reportProgress(p, label: label) }
                    }
                    set(1, .done)
                }
            }
            try checkCancelled()

            // 2. Verificación
            currentStep = 2
            set(2, .running)
            if let expectedHash {
                let actual = try await Task.detached(priority: .userInitiated) {
                    try Checksum.sha256(of: isoURL)
                }.value
                if actual.lowercased() != expectedHash.lowercased() {
                    try? FileManager.default.removeItem(at: isoURL)
                    throw DownloadError.checksumMismatch(expected: expectedHash, actual: actual)
                }
            }
            let info = try await DiskImageInspector.inspectWindowsISO(isoURL)
            guard info.isARM64, info.hasInstallImage else {
                throw InstallMediaError.notWindowsARM(isoURL.lastPathComponent)
            }
            if let lang = info.languageTag {
                config.windowsLanguage = lang
                if WindowsLanguage.forTag(config.keyboardLayout) == nil { config.keyboardLayout = lang }
            }
            config.installerISOPath = isoURL.path
            set(2, .done, expectedHash != nil ? L10n.tr("install.hashOK") : L10n.tr("install.structureOK"))
            try checkCancelled()

            // 3. Controladores virtio
            currentStep = 3
            set(3, .running)
            let virtioURL = library.cacheURL.appendingPathComponent(VirtioDownloader.fileName)
            if !FileManager.default.fileExists(atPath: virtioURL.path) {
                lastAnnouncedPercent = -1
                let d = FileDownloader()
                downloader = d
                let label = L10n.tr("install.downloadingDrivers")
                _ = try await d.download(VirtioDownloader.url, to: virtioURL) { [weak self] p in
                    Task { @MainActor in self?.reportProgress(p, label: label) }
                }
            }
            do {
                try await DiskImageInspector.verifyVirtioISO(virtioURL)
            } catch {
                try? FileManager.default.removeItem(at: virtioURL)
                throw error
            }
            set(3, .done)
            try checkCancelled()

            // 4. Disco y firmware
            currentStep = 4
            set(4, .running)
            if config.bridgePort == 0 { config.bridgePort = GuestBridgeServer.choosePort() }
            let bundle = try await library.create(config, tools: tools)
            set(4, .done)

            // 5. Medio desatendido
            currentStep = 5
            set(5, .running)
            do {
                _ = try await UnattendMediaBuilder.build(config: config, account: account, bundle: bundle)
            } catch {
                try? FileManager.default.removeItem(at: bundle.url)
                throw error
            }
            set(5, .done)

            // 6. Arranque
            currentStep = 6
            set(6, .running)
            let controller = MachineController(bundle: bundle, config: config)
            model.add(controller)
            finished = true
            set(6, .done)
            await controller.start()
        } catch {
            if let e = error as? DownloadError, case .cancelled = e {
                set(currentStep, .failed, L10n.tr("install.cancelled"))
                failure = L10n.tr("install.cancelled")
                return
            }
            let message = ErrorDescriber.describe(error)
            set(currentStep, .failed, message)
            failure = message
            announcer.say(L10n.tr("install.failed %@", message) + " " + L10n.tr("install.retryHint"), kind: .error)
        }
    }
}
