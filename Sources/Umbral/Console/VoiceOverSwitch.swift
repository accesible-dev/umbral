// SPDX-License-Identifier: MIT
import AppKit
import ApplicationServices
import UmbralCore

/// Desactiva VoiceOver mientras el teclado está en Windows y lo vuelve a
/// activar al devolverlo al Mac. Así las combinaciones con Control-Opción
/// (la tecla VO) llegan a Windows y solo habla el lector de Windows.
///
/// Envía Comando-F5, el atajo de macOS para VoiceOver, como si se pulsara
/// en el teclado. Necesita el permiso de Accesibilidad (el mismo que la
/// captura de atajos del sistema).
@MainActor
final class VoiceOverSwitch {
    static let shared = VoiceOverSwitch()

    /// VoiceOver se desactivó al pasar el teclado a Windows.
    private(set) var turnedOffByUmbral = false

    /// Al pasar el teclado a Windows.
    func keyboardToWindows() {
        guard Preferences.shared.voiceOverOffInWindows, NSWorkspace.shared.isVoiceOverEnabled,
              AXIsProcessTrusted() else { return }
        toggle()
        turnedOffByUmbral = true
        Log.info("VoiceOver desactivado al pasar el teclado a Windows")
    }

    /// Al devolver el teclado al Mac (por atajo, menú, otra ventana o al salir).
    func keyboardToMac() {
        guard turnedOffByUmbral else { return }
        turnedOffByUmbral = false
        guard !NSWorkspace.shared.isVoiceOverEnabled else { return }
        toggle()
        Log.info("VoiceOver activado al devolver el teclado al Mac")
    }

    /// Comando-F5 (tecla virtual F5, sin depender de la fila multimedia).
    private func toggle() {
        let source = CGEventSource(stateID: .hidSystemState)
        let f5: CGKeyCode = 0x60
        let cmd: CGKeyCode = 0x37
        let events = [
            CGEvent(keyboardEventSource: source, virtualKey: cmd, keyDown: true),
            CGEvent(keyboardEventSource: source, virtualKey: f5, keyDown: true),
            CGEvent(keyboardEventSource: source, virtualKey: f5, keyDown: false),
            CGEvent(keyboardEventSource: source, virtualKey: cmd, keyDown: false)
        ]
        for (i, e) in events.enumerated() {
            e?.flags = (i == 3) ? [] : .maskCommand
            e?.post(tap: .cghidEventTap)
        }
    }
}
