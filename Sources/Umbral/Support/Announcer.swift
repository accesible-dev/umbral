// SPDX-License-Identifier: MIT
import AppKit
import AVFoundation
import UmbralCore

/// Avisos hablados.
///
/// - Con VoiceOver activo: anuncio de accesibilidad (VoiceOver lo lee con su voz).
/// - Con VoiceOver desactivado (por ejemplo, mientras el teclado está en
///   Windows): voz del sistema, si el usuario lo permite en Ajustes.
/// - Sonidos opcionales para éxito, aviso y error.
/// Todos los avisos se guardan en un historial que se puede revisar.
@MainActor
final class Announcer: ObservableObject {
    static let shared = Announcer()

    enum Kind { case info, success, warning, error, progress }

    struct Entry: Identifiable {
        let id = UUID()
        let date: Date
        let text: String
        let kind: Kind
    }

    @Published private(set) var history: [Entry] = []
    private let synth = AVSpeechSynthesizer()
    private let prefs = Preferences.shared

    func say(_ text: String, kind: Kind = .info) {
        Log.info("Aviso: \(text)")
        history.insert(Entry(date: Date(), text: text, kind: kind), at: 0)
        if history.count > 100 { history.removeLast(history.count - 100) }

        if prefs.playSounds {
            switch kind {
            case .success: NSSound(named: "Glass")?.play()
            case .warning: NSSound(named: "Funk")?.play()
            case .error: NSSound(named: "Basso")?.play()
            case .info, .progress: break
            }
        }

        if NSWorkspace.shared.isVoiceOverEnabled {
            let priority: NSAccessibilityPriorityLevel = (kind == .error || kind == .warning || kind == .success) ? .high : .medium
            let element: Any
            if let window = NSApp.keyWindow ?? NSApp.mainWindow { element = window } else { element = NSApp as Any }
            NSAccessibility.post(element: element, notification: .announcementRequested, userInfo: [
                .announcement: text,
                .priority: priority.rawValue
            ])
        } else if prefs.speakWhenVoiceOverOff {
            if kind == .progress && synth.isSpeaking { return }
            let u = AVSpeechUtterance(string: text)
            u.rate = max(AVSpeechUtteranceMinimumSpeechRate, min(AVSpeechUtteranceMaximumSpeechRate, prefs.speechRate))
            u.voice = AVSpeechSynthesisVoice(language: L10n.interfaceLanguage == "en" ? "en-US" : "es-ES")
            if kind == .error || kind == .warning { synth.stopSpeaking(at: .immediate) }
            synth.speak(u)
        }
    }

    func stopSpeaking() { synth.stopSpeaking(at: .immediate) }
}
