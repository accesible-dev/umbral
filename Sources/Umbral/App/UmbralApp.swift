// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import UmbralCore

@main
@MainActor
struct UmbralApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.shared
    @StateObject private var prefs = Preferences.shared

    var body: some Scene {
        WindowGroup(L10n.tr("app.windowTitle"), id: "main") {
            ContentView()
                .environmentObject(model)
                .environmentObject(prefs)
                .environmentObject(Announcer.shared)
                .frame(minWidth: 760, minHeight: 520)
        }
        .commands { UmbralCommands(model: model) }

        Settings {
            PreferencesView()
                .environmentObject(prefs)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.info("Umbral iniciado")
        Task { await KeyboardRemapper.shared.recoverIfNeeded() }
        // Por si Umbral se cerró de golpe con el teclado en Windows.
        SymbolicHotKeys.restore()
        Task {
            // Se espera un poco para que la ventana y VoiceOver estén listos.
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            // Primero las actualizaciones (se instalan solo sin máquinas
            // encendidas) y después las máquinas que arrancan solas.
            if Preferences.shared.checkUpdatesAtLaunch {
                await AppUpdater.shared.check(manual: false)
            }
            AppModel.shared.startAutoStartMachines()
        }
    }

    /// Doble clic en una máquina `.umbralvm` (o arrastrarla al icono de Umbral).
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.pathExtension.lowercased() == "umbralvm" || url.pathExtension.lowercased() == "zip" {
            AppModel.shared.openFromFinder(url)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let running = AppModel.shared.machinesRunning()
        guard !running.isEmpty else { return .terminateNow }
        // El Mac se apaga, se reinicia o se cierra la sesión: se apaga
        // Windows correctamente sin preguntar (como haría Parallels).
        if Self.isSystemShutdown() {
            Announcer.shared.say(L10n.tr("quit.systemShutdown"), kind: .warning)
            shutdownAndQuit(running, maxSeconds: 90)
            return .terminateLater
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.tr("quit.running.title")
        alert.informativeText = L10n.tr("quit.running.message %@", running.map(\.name).joined(separator: ", "))
        alert.addButton(withTitle: L10n.tr("quit.running.shutdown"))
        alert.addButton(withTitle: L10n.tr("quit.running.cancel"))
        alert.addButton(withTitle: L10n.tr("quit.running.force"))
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            shutdownAndQuit(running, maxSeconds: 180)
            return .terminateLater
        case .alertThirdButtonReturn:
            for m in running { m.forceStop() }
            Thread.sleep(forTimeInterval: 3)
            return .terminateNow
        default:
            return .terminateCancel
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        KeyboardRemapper.shared.deactivateSynchronously()
        SymbolicHotKeys.restore()
        // Si se sale con el teclado en Windows, VoiceOver vuelve a activarse.
        VoiceOverSwitch.shared.keyboardToMac()
        AppUpdater.shared.installPendingOnQuit()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Apaga las máquinas, espera a que terminen (con límite) y deja salir.
    private func shutdownAndQuit(_ running: [MachineController], maxSeconds: Int) {
        Task { @MainActor in
            for m in running { await m.shutdown() }
            for _ in 0..<maxSeconds {
                if AppModel.shared.machinesRunning().isEmpty { break }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            for m in AppModel.shared.machinesRunning() { m.forceStop() }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            NSApp.reply(toApplicationShouldTerminate: true)
        }
    }

    /// La orden de salir viene de apagar, reiniciar o cerrar la sesión del Mac.
    private static func isSystemShutdown() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              let reason = event.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))?.enumCodeValue else {
            return false
        }
        return [AEKeyword(kAEShutDown), AEKeyword(kAERestart), AEKeyword(kAEReallyLogOut),
                AEKeyword(kAELogOut), AEKeyword(kAEShowRestartDialog), AEKeyword(kAEShowShutdownDialog)]
            .contains(reason)
    }
}

/// Menús nativos con atajos de teclado (lista completa en docs/ATAJOS.md).
@MainActor
struct UmbralCommands: Commands {
    @ObservedObject var model: AppModel

    private var m: MachineController? { model.selected }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(L10n.tr("menu.new")) { model.showingWizard = true }
                .keyboardShortcut("n")
            Button(L10n.tr("menu.import")) { model.importMachine() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Divider()
            Button(L10n.tr("menu.export")) { if let m { model.exportBackup(m) } }
                .disabled(m == nil)
            Button(L10n.tr("menu.clone")) { if let m { model.clone(m) } }
                .disabled(m == nil)
            Button(L10n.tr("menu.showInFinder")) { if let m { model.showInFinder(m) } }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(m == nil)
            Divider()
            Button(L10n.tr("menu.delete")) { if let m { model.confirmDelete(m) } }
                .keyboardShortcut(.delete, modifiers: [.command])
                .disabled(m == nil)
        }

        CommandMenu(L10n.tr("menu.machine")) {
            Button(L10n.tr("action.start")) {
                guard let m else { return }
                if m.runState == .paused { Task { await m.resume() } } else { Task { await m.start() } }
            }
            .keyboardShortcut("r")
            .disabled(m == nil || m?.runState == .running || m?.runState == .starting)

            Button(L10n.tr("action.captureKeyboard")) { if let m { model.captureKeyboard(for: m) } }
                .disabled(m?.isRunning != true)

            Button(L10n.tr("action.releaseKeyboard")) { if let m { model.releaseKeyboard(for: m) } }
                .disabled(m?.isRunning != true)

            Button(L10n.tr("action.openConsole")) { if let m { model.openConsole(for: m) } }
                .keyboardShortcut(.return, modifiers: [.command])
                .disabled(m?.isRunning != true)

            Button(L10n.tr("action.pause")) { if let m { Task { await m.pause() } } }
                .keyboardShortcut("p", modifiers: [.command, .option])
                .disabled(m?.runState != .running)

            Button(L10n.tr("action.shutdown")) { if let m { Task { await m.shutdown() } } }
                .keyboardShortcut(".", modifiers: [.command, .option])
                .disabled(m?.isRunning != true && m?.runState != .paused)

            Button(L10n.tr("action.forceStop")) { if let m { model.confirmForceStop(m) } }
                .keyboardShortcut(".", modifiers: [.command, .option, .shift])
                .disabled(m?.isActive != true)

            Button(L10n.tr("action.reset")) { if let m { model.confirmReset(m) } }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .disabled(m?.isRunning != true)

            Divider()

            Button(L10n.tr("action.cad")) { if let m { Task { await m.sendCtrlAltDelete() } } }
                .keyboardShortcut(.delete, modifiers: [.command, .option])
                .disabled(m?.isRunning != true)

            Button(L10n.tr("action.toggleNarrator")) {
                if let m { Task { await m.sendCombo(["meta_l", "ctrl", "ret"], announce: L10n.tr("announce.narratorToggled")) } }
            }
            .keyboardShortcut("n", modifiers: [.command, .option])
            .disabled(m?.isRunning != true)

            Button(L10n.tr("action.typeClipboard")) { if let m { Task { await m.typeClipboard() } } }
                .keyboardShortcut("v", modifiers: [.command, .option])
                .disabled(m?.isRunning != true)

            Button(L10n.tr("action.status")) { m?.announceStatus() }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(m == nil)

            Divider()

            Button(L10n.tr("action.readScreen")) { m?.readScreen() }
                .keyboardShortcut("l", modifiers: [.command, .option])
                .disabled(m?.isRunning != true)

            Button(L10n.tr("action.copyScreenText")) { m?.copyScreenText() }
                .keyboardShortcut("l", modifiers: [.command, .option, .shift])
                .disabled(m?.isRunning != true)

            Button(L10n.tr("action.openApp")) { model.appsFor = m }
                .keyboardShortcut("o", modifiers: [.command, .option])
                .disabled(m?.isRunning != true)

            Button(L10n.tr("action.installProgram")) { m?.chooseInstallerToRun() }
                .disabled(m?.isRunning != true || m?.config.fileSharing != true)

            Button(L10n.tr("action.sendFiles")) { m?.chooseFilesToSend() }
                .keyboardShortcut("a", modifiers: [.command, .option])
                .disabled(m?.isRunning != true || m?.config.fileSharing != true)

            Button(L10n.tr("action.exchangeToMac")) { if let m { Task { await m.exchangeToMac() } } }
                .keyboardShortcut("e", modifiers: [.command, .option])
                .disabled(m == nil || m?.exchangeLocation == .notCreated)

            Button(L10n.tr("action.exchangeToWindows")) { if let m { Task { await m.exchangeToWindows() } } }
                .keyboardShortcut("w", modifiers: [.command, .option])
                .disabled(m?.isRunning != true || m?.exchangeLocation == .notCreated)

            Button(L10n.tr("action.usb")) { model.usbFor = m }
                .keyboardShortcut("u", modifiers: [.command, .option])
                .disabled(m?.isRunning != true)

            Divider()

            Button(L10n.tr("action.snapshots")) { model.snapshotsFor = m }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(m == nil)

            Button(L10n.tr("action.settings")) { model.settingsFor = m }
                .keyboardShortcut(",", modifiers: [.command, .option])
                .disabled(m == nil)
        }

        CommandGroup(replacing: .help) {
            Button(L10n.tr("menu.help")) { model.showingHelp = true }
                .keyboardShortcut("?", modifiers: [.command])
            Button(L10n.tr("menu.checkUpdates")) { Task { await AppUpdater.shared.check(manual: true) } }
            Button(L10n.tr("menu.saveDiagnostics")) { model.saveDiagnostics() }
            Button(L10n.tr("menu.stopSpeech")) { Announcer.shared.stopSpeaking() }
                .keyboardShortcut(".", modifiers: [.command, .control])
        }
    }
}
