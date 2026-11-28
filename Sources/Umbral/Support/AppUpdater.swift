// SPDX-License-Identifier: MIT
import AppKit
import Combine
import UmbralCore

/// Actualización automática de Umbral desde GitHub Releases.
///
/// Al abrir la app (y desde Ayuda > Buscar actualizaciones) consulta la
/// última versión publicada. Si hay una nueva, avisa, la descarga, comprueba
/// su suma SHA-256, su identificador, su versión y su firma, y la instala:
/// - sin máquinas encendidas: Umbral se cierra y se vuelve a abrir ya actualizado;
/// - con máquinas encendidas: se instala cuando el usuario cierre Umbral, para
///   no interrumpir Windows.
@MainActor
final class AppUpdater: ObservableObject {
    static let shared = AppUpdater()

    @Published private(set) var isWorking = false
    private var pendingStagedApp: URL?
    private let announcer = Announcer.shared
    private let prefs = Preferences.shared
    private let installer = UpdateInstaller()
    private var lastAnnouncedQuarter = -1

    private var repository: String {
        (Bundle.main.object(forInfoDictionaryKey: "UmbralGitHubRepository") as? String) ?? ""
    }

    private var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
    }

    /// - Parameter manual: verdadero cuando el usuario lo pide desde el menú
    ///   (entonces también se anuncia que no hay novedades o los errores de red).
    func check(manual: Bool) async {
        guard !isWorking else {
            if manual { announcer.say(L10n.tr("update.busy")) }
            return
        }
        if pendingStagedApp != nil {
            if manual { announcer.say(L10n.tr("update.pendingQuit")) }
            return
        }
        let checker = UpdateChecker(repository: repository)
        guard checker.isConfigured else {
            if manual { announcer.say(L10n.tr("update.notConfigured"), kind: .warning) }
            return
        }
        isWorking = true
        defer { isWorking = false }
        if manual { announcer.say(L10n.tr("update.checking")) }

        let release: UpdateChecker.Release
        do {
            guard let r = try await checker.latest(), UpdateChecker.isNewer(r.version, than: currentVersion) else {
                if manual { announcer.say(L10n.tr("update.none %@", currentVersion), kind: .success) }
                return
            }
            release = r
        } catch {
            if manual { announcer.say(L10n.tr("update.failed %@", ErrorDescriber.describe(error)), kind: .error) }
            return
        }

        // Recién publicada, GitHub aún está compilando y adjuntando el DMG:
        // se esperará a la próxima vez en lugar de dar un error.
        guard release.dmgURL != nil, release.sha256URL != nil else {
            if manual { announcer.say(L10n.tr("update.notReadyYet %@", release.version)) }
            return
        }

        announcer.say(L10n.tr("update.found %@ %@", release.version, currentVersion), kind: .success)

        let target = Bundle.main.bundleURL
        guard prefs.autoInstallUpdates else {
            offerManualDownload(release)
            return
        }
        guard UpdateInstaller.canReplace(appAt: target) else {
            announcer.say(L10n.tr("update.cannotReplace"), kind: .warning)
            offerManualDownload(release)
            return
        }

        do {
            lastAnnouncedQuarter = -1
            let staged = try await installer.prepare(release) { [weak self] p in
                Task { @MainActor in self?.reportProgress(p) }
            }
            if AppModel.shared.machinesRunning().isEmpty {
                announcer.say(L10n.tr("update.installingNow %@", release.version), kind: .success)
                try installer.scheduleInstall(stagedApp: staged, target: target, relaunch: true)
                // Se deja tiempo para que se oiga el aviso antes de cerrar.
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                NSApp.terminate(nil)
            } else {
                pendingStagedApp = staged
                announcer.say(L10n.tr("update.readyOnQuit %@", release.version), kind: .success)
            }
        } catch {
            announcer.say(L10n.tr("update.failed %@", ErrorDescriber.describe(error)), kind: .error)
            offerManualDownload(release)
        }
    }

    private func reportProgress(_ p: DownloadProgress) {
        let quarter = Int(p.fraction * 4)
        guard quarter > lastAnnouncedQuarter, quarter < 4 else { return }
        lastAnnouncedQuarter = quarter
        announcer.say(L10n.tr("update.downloading %ld", Int(p.fraction * 100)), kind: .progress)
    }

    private func offerManualDownload(_ release: UpdateChecker.Release) {
        AppModel.shared.pendingConfirmation = AppModel.Confirmation(
            title: L10n.tr("update.available.title %@", release.version),
            message: L10n.tr("update.available.message %@", currentVersion),
            destructiveLabel: L10n.tr("update.available.button")) {
                NSWorkspace.shared.open(release.dmgURL ?? release.pageURL)
            }
    }

    /// Llamado al cerrar Umbral: si hay una versión preparada, se instala
    /// ahora (sin volver a abrir la app).
    func installPendingOnQuit() {
        guard let staged = pendingStagedApp else { return }
        do {
            try installer.scheduleInstall(stagedApp: staged, target: Bundle.main.bundleURL, relaunch: false)
        } catch {
            Log.error("No se pudo programar la actualización: \(error.localizedDescription)")
        }
    }
}
