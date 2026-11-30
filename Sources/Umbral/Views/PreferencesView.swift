// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import UmbralCore
import ServiceManagement
import ApplicationServices

@MainActor
struct PreferencesView: View {
    @EnvironmentObject var prefs: Preferences

    var body: some View {
        Form {
            Section(L10n.tr("prefs.speech")) {
                Toggle(L10n.tr("prefs.speakWhenVOOff"), isOn: $prefs.speakWhenVoiceOverOff)
                Text(L10n.tr("prefs.speakWhenVOOff.help")).font(.callout).foregroundStyle(.secondary)
                Slider(value: $prefs.speechRate, in: 0.3...0.8) {
                    Text(L10n.tr("prefs.speechRate"))
                }
                .accessibilityValue(L10n.tr("progress.percent %ld", Int((prefs.speechRate - 0.3) / 0.5 * 100)))
                Toggle(L10n.tr("prefs.sounds"), isOn: $prefs.playSounds)
                Toggle(L10n.tr("prefs.announceClipboard"), isOn: $prefs.announceClipboard)
                Picker(L10n.tr("prefs.progressEvery"), selection: $prefs.announceProgressEvery) {
                    Text(L10n.tr("prefs.every %ld", 5)).tag(5)
                    Text(L10n.tr("prefs.every %ld", 10)).tag(10)
                    Text(L10n.tr("prefs.every %ld", 25)).tag(25)
                }
                Button(L10n.tr("prefs.test")) { Announcer.shared.say(L10n.tr("prefs.testMessage"), kind: .success) }
            }

            Section(L10n.tr("prefs.keyboard")) {
                ShortcutRecorder(title: L10n.tr("prefs.captureShortcut"), chord: $prefs.captureChord)
                ShortcutRecorder(title: L10n.tr("prefs.releaseShortcut"), chord: $prefs.releaseChord)
                Text(L10n.tr("prefs.shortcut.help")).font(.callout).foregroundStyle(.secondary)
                Button(L10n.tr("prefs.resetShortcuts")) {
                    prefs.resetShortcuts()
                    Announcer.shared.say(L10n.tr("prefs.shortcutsReset"))
                }
                Toggle(L10n.tr("prefs.openConsole"), isOn: $prefs.openConsoleOnStart)
                Toggle(L10n.tr("prefs.captureOnOpen"), isOn: $prefs.captureOnConsoleOpen)
                Toggle(L10n.tr("prefs.recaptureOnReturn"), isOn: $prefs.recaptureOnReturn)
                Text(axTrusted ? L10n.tr("prefs.ax.on") : L10n.tr("prefs.ax.off"))
                Button(L10n.tr("prefs.ax.open")) { openAccessibilitySettings() }
                    .accessibilityHint(L10n.tr("prefs.ax.help"))
                Toggle(L10n.tr("prefs.voiceOverOff"), isOn: $prefs.voiceOverOffInWindows)
                Text(L10n.tr("prefs.voiceOverOff.help")).font(.callout).foregroundStyle(.secondary)
                Toggle(L10n.tr("prefs.systemShortcuts"), isOn: $prefs.captureSystemShortcuts)
                Text(L10n.tr("prefs.systemShortcuts.help")).font(.callout).foregroundStyle(.secondary)
            }

            Section(L10n.tr("prefs.screen")) {
                Picker(L10n.tr("prefs.screenRefresh"), selection: $prefs.screenRefreshSeconds) {
                    Text(L10n.tr("prefs.screenRefresh.auto")).tag(-1)
                    Text(L10n.tr("prefs.screenRefresh.never")).tag(0)
                    Text(L10n.tr("prefs.screenRefresh.every %ld", 1)).tag(1)
                    Text(L10n.tr("prefs.screenRefresh.every %ld", 2)).tag(2)
                    Text(L10n.tr("prefs.screenRefresh.every %ld", 5)).tag(5)
                }
                Text(L10n.tr("prefs.screenRefresh.help")).font(.callout).foregroundStyle(.secondary)
            }

            Section(L10n.tr("prefs.startup")) {
                Toggle(L10n.tr("prefs.openAtLogin"), isOn: Binding(
                    get: { openAtLogin },
                    set: { setOpenAtLogin($0) }))
                Text(L10n.tr("prefs.openAtLogin.help")).font(.callout).foregroundStyle(.secondary)
            }

            Section(L10n.tr("prefs.updates")) {
                Toggle(L10n.tr("prefs.checkUpdates"), isOn: $prefs.checkUpdatesAtLaunch)
                Toggle(L10n.tr("prefs.autoInstall"), isOn: $prefs.autoInstallUpdates)
                Text(L10n.tr("prefs.privacy")).font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 640)
        .onAppear {
            openAtLogin = SMAppService.mainApp.status == .enabled
            axTrusted = AXIsProcessTrusted()
        }
        // Al volver de Ajustes del Sistema se actualiza el estado del permiso.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            axTrusted = AXIsProcessTrusted()
        }
    }

    @State private var openAtLogin = false
    @State private var axTrusted = false

    /// Abre la lista de Privacidad y seguridad, Accesibilidad. La primera vez
    /// también pide a macOS que añada Umbral a esa lista.
    private func openAccessibilitySettings() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        Announcer.shared.say(L10n.tr("prefs.ax.instructions"))
    }

    /// Abrir Umbral al iniciar sesión en el Mac (ítem de inicio de macOS).
    private func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            Announcer.shared.say(L10n.tr("prefs.openAtLogin.failed %@", error.localizedDescription), kind: .warning)
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
        if on && SMAppService.mainApp.status == .requiresApproval {
            Announcer.shared.say(L10n.tr("prefs.openAtLogin.approve"), kind: .warning)
        }
    }
}

/// Botón que graba un atajo: al activarlo, la siguiente combinación de
/// teclas se guarda (Escape cancela). Rechaza combinaciones con
/// Control-Opción (VoiceOver) o con un solo modificador.
@MainActor
struct ShortcutRecorder: View {
    let title: String
    @Binding var chord: KeyChord
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Button(recording ? L10n.tr("shortcut.recording") : chord.spokenName) {
                recording ? stop() : start()
            }
            .accessibilityLabel(L10n.tr("shortcut.label %@ %@", title, chord.spokenName))
            .accessibilityHint(L10n.tr("shortcut.hint"))
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        Announcer.shared.say(L10n.tr("shortcut.pressNow"))
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 0x35 && event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
                stop()
                Announcer.shared.say(L10n.tr("shortcut.cancelled"))
                return nil
            }
            var m: KeyChord.Modifiers = []
            let f = event.modifierFlags
            if f.contains(.control) { m.insert(.control) }
            if f.contains(.option) { m.insert(.option) }
            if f.contains(.shift) { m.insert(.shift) }
            if f.contains(.command) { m.insert(.command) }
            let candidate = KeyChord(keyCode: event.keyCode, modifiers: m)
            if candidate.isSafeAsGlobalShortcut {
                chord = candidate
                stop()
                Announcer.shared.say(L10n.tr("shortcut.saved %@", candidate.spokenName), kind: .success)
            } else {
                Announcer.shared.say(L10n.tr("shortcut.unsafe"), kind: .warning)
            }
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
