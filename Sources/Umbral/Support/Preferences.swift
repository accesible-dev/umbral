// SPDX-License-Identifier: MIT
import Foundation
import AppKit
import Combine
import UmbralCore

/// Preferencias generales de la aplicación (Umbral > Ajustes).
final class Preferences: ObservableObject {
    static let shared = Preferences()
    private let d = UserDefaults.standard

    @Published var speakWhenVoiceOverOff: Bool { didSet { d.set(speakWhenVoiceOverOff, forKey: "speakWhenVoiceOverOff") } }
    @Published var playSounds: Bool { didSet { d.set(playSounds, forKey: "playSounds") } }
    @Published var announceClipboard: Bool { didSet { d.set(announceClipboard, forKey: "announceClipboard") } }
    @Published var announceProgressEvery: Int { didSet { d.set(announceProgressEvery, forKey: "announceProgressEvery") } }
    @Published var openConsoleOnStart: Bool { didSet { d.set(openConsoleOnStart, forKey: "openConsoleOnStart") } }
    @Published var captureOnConsoleOpen: Bool { didSet { d.set(captureOnConsoleOpen, forKey: "captureOnConsoleOpen") } }
    @Published var checkUpdatesAtLaunch: Bool { didSet { d.set(checkUpdatesAtLaunch, forKey: "checkUpdatesAtLaunch") } }
    @Published var autoInstallUpdates: Bool { didSet { d.set(autoInstallUpdates, forKey: "autoInstallUpdates") } }
    @Published var speechRate: Float { didSet { d.set(speechRate, forKey: "speechRate") } }
    /// Devolver el teclado a Windows al volver a su ventana si se perdió sin pedirlo.
    @Published var recaptureOnReturn: Bool { didSet { d.set(recaptureOnReturn, forKey: "recaptureOnReturn") } }
    /// Enviar a Windows también los atajos que macOS se queda (Comando-Tab,
    /// Control-flechas, fila de teclas F). Necesita el permiso de Accesibilidad.
    @Published var captureSystemShortcuts: Bool { didSet { d.set(captureSystemShortcuts, forKey: "captureSystemShortcuts") } }
    /// Desactivar VoiceOver mientras el teclado está en Windows.
    @Published var voiceOverOffInWindows: Bool { didSet { d.set(voiceOverOffInWindows, forKey: "voiceOverOffInWindows") } }
    /// Cada cuántos segundos se actualiza la imagen de Windows en la consola:
    /// -1 automático (cada 2 segundos), 0 nunca. Las capturas en PPM apenas
    /// detienen Windows (las de PNG cortaban el sonido).
    @Published var screenRefreshSeconds: Int { didSet { d.set(screenRefreshSeconds, forKey: "screenRefreshSeconds") } }

    /// Intervalo efectivo (nil = no actualizar la imagen).
    var effectiveScreenRefresh: TimeInterval? {
        switch screenRefreshSeconds {
        case ..<0: return 2
        case 0: return nil
        default: return TimeInterval(screenRefreshSeconds)
        }
    }
    @Published var releaseChord: KeyChord { didSet { save(releaseChord, "releaseChord") } }
    @Published var captureChord: KeyChord { didSet { save(captureChord, "captureChord") } }

    private init() {
        d.register(defaults: [
            "speakWhenVoiceOverOff": true,
            "playSounds": true,
            "announceClipboard": true,
            "announceProgressEvery": 10,
            "openConsoleOnStart": true,
            "captureOnConsoleOpen": false,
            "checkUpdatesAtLaunch": true,
            "autoInstallUpdates": true,
            "speechRate": 0.55,
            "screenRefreshSeconds": -1,
            "recaptureOnReturn": true,
            "captureSystemShortcuts": true,
            "voiceOverOffInWindows": true
        ])
        speakWhenVoiceOverOff = d.bool(forKey: "speakWhenVoiceOverOff")
        playSounds = d.bool(forKey: "playSounds")
        announceClipboard = d.bool(forKey: "announceClipboard")
        announceProgressEvery = d.integer(forKey: "announceProgressEvery")
        openConsoleOnStart = d.bool(forKey: "openConsoleOnStart")
        captureOnConsoleOpen = d.bool(forKey: "captureOnConsoleOpen")
        checkUpdatesAtLaunch = d.bool(forKey: "checkUpdatesAtLaunch")
        autoInstallUpdates = d.bool(forKey: "autoInstallUpdates")
        speechRate = d.float(forKey: "speechRate")
        screenRefreshSeconds = d.integer(forKey: "screenRefreshSeconds")
        recaptureOnReturn = d.bool(forKey: "recaptureOnReturn")
        captureSystemShortcuts = d.bool(forKey: "captureSystemShortcuts")
        voiceOverOffInWindows = d.bool(forKey: "voiceOverOffInWindows")
        releaseChord = Preferences.load("releaseChord") ?? .defaultRelease
        captureChord = Preferences.load("captureChord") ?? .defaultCapture
    }

    private func save(_ chord: KeyChord, _ key: String) {
        if let data = try? JSONEncoder().encode(chord) { d.set(data, forKey: key) }
    }

    private static func load(_ key: String) -> KeyChord? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(KeyChord.self, from: data)
    }

    func resetShortcuts() {
        releaseChord = .defaultRelease
        captureChord = .defaultCapture
    }
}
