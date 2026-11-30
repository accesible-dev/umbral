// SPDX-License-Identifier: MIT
import AppKit
import ApplicationServices
import UmbralCore

/// Captura de los atajos del sistema mientras el teclado está en Windows.
///
/// macOS se queda con algunas combinaciones antes de que lleguen a la
/// ventana de Umbral: Comando-Tabulador, Comando-Espacio, Control con las
/// flechas (Mission Control y escritorios) y la fila superior de teclas
/// (brillo, volumen, Launchpad…). Con un «event tap» de macOS, Umbral recibe
/// esas teclas primero y las envía a Windows. La fila superior se convierte
/// en F1–F12, así que Alt-F4 llega sin pulsar Fn.
///
/// Necesita el permiso de Accesibilidad (Ajustes del Sistema, Privacidad y
/// seguridad, Accesibilidad). Sin él, Umbral funciona como antes.
@MainActor
final class SystemKeyTap {
    static let shared = SystemKeyTap()

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private weak var target: KeyCaptureView?
    private var promptedThisLaunch = false

    var isActive: Bool { tap != nil }

    /// Hay permiso de Accesibilidad.
    var isTrusted: Bool { AXIsProcessTrusted() }

    /// Empieza a capturar para la vista indicada. Devuelve `false` si no hay
    /// permiso (y la primera vez abre el aviso de macOS para concederlo).
    @discardableResult
    func start(for view: KeyCaptureView) -> Bool {
        target = view
        // Los atajos globales de macOS se desactivan aunque no haya permiso
        // de Accesibilidad: así Comando-Tab, Control-flechas y Comando-Espacio
        // llegan a la ventana de Umbral y de ahí a Windows.
        SymbolicHotKeys.disable()
        hotKeysDisabled = true
        if tap != nil { return true }
        guard isTrusted else {
            Log.info("Captura de atajos del sistema sin permiso de Accesibilidad (solo atajos globales)")
            if !promptedThisLaunch {
                promptedThisLaunch = true
                let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
                Announcer.shared.say(L10n.tr("systemKeys.needPermission"), kind: .warning)
            }
            return false
        }
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        var mask: CGEventMask = 0
        for t in types { mask |= CGEventMask(1) << CGEventMask(t.rawValue) }
        mask |= CGEventMask(1) << CGEventMask(Self.systemDefinedType)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: systemKeyTapCallback, userInfo: nil) else {
            Log.error("No se pudo crear la captura de atajos del sistema")
            return false
        }
        tap = port
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        Log.info("Captura de atajos del sistema activada")
        return true
    }

    private var hotKeysDisabled = false

    func stop() {
        if hotKeysDisabled {
            SymbolicHotKeys.restore()
            hotKeysDisabled = false
        }
        guard let port = tap else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(port)
        tap = nil
        source = nil
        target = nil
        Log.info("Captura de atajos del sistema desactivada")
    }

    /// NX_SYSDEFINED: teclas de brillo, volumen y multimedia.
    static let systemDefinedType: UInt32 = 14

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = tap { CGEvent.tapEnable(tap: port, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard let view = target, view.isCaptured, view.window?.isKeyWindow == true,
              NSApp.isActive else {
            return Unmanaged.passUnretained(event)
        }
        if type.rawValue == Self.systemDefinedType {
            guard let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else {
                return Unmanaged.passUnretained(event)
            }
            let code = Int((ns.data1 & 0xFFFF_0000) >> 16)
            let down = ((ns.data1 & 0xFF00) >> 8) == 0x0A
            guard let fkey = Self.functionKey(forMediaKey: code) else {
                return Unmanaged.passUnretained(event)
            }
            view.sendFunctionKey(fkey, down: down)
            return nil
        }
        guard let ns = NSEvent(cgEvent: event) else { return Unmanaged.passUnretained(event) }
        // Comando-F5 sigue activando o desactivando VoiceOver.
        if Self.isVoiceOverToggle(ns) { return Unmanaged.passUnretained(event) }
        return view.handleTappedKey(ns) ? nil : Unmanaged.passUnretained(event)
    }

    /// Comando-F5 (o Comando con la tecla de dictado): VoiceOver.
    static func isVoiceOverToggle(_ e: NSEvent) -> Bool {
        guard e.type == .keyDown || e.type == .keyUp else { return false }
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
        return mods == .command && (e.keyCode == 0x60 || e.keyCode == 0xB0)
    }

    /// Fila superior del teclado del Mac → código de tecla F del Mac.
    static func functionKey(forMediaKey code: Int) -> UInt16? {
        switch code {
        case 3: return 0x7A   // brillo -  → F1
        case 2: return 0x78   // brillo +  → F2
        case 18, 20: return 0x62  // anterior → F7
        case 16: return 0x64  // reproducir → F8
        case 17, 19: return 0x65  // siguiente → F9
        case 7: return 0x6D   // silencio → F10
        case 1: return 0x67   // volumen - → F11
        case 0: return 0x6F   // volumen + → F12
        default: return nil
        }
    }

    /// Teclas especiales que llegan como teclas normales (Mission Control,
    /// Spotlight, Launchpad, dictado, No molestar) → F3–F6.
    static func functionKey(forSpecialKeyCode code: UInt16) -> UInt16? {
        switch code {
        case 0xA0: return 0x63          // Mission Control → F3
        case 0x83, 0xB1: return 0x76    // Launchpad / Spotlight → F4
        case 0xB0: return 0x60          // Dictado → F5
        case 0xB2: return 0x61          // No molestar → F6
        default: return nil
        }
    }
}

private func systemKeyTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                                  userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    // El «tap» se añadió al bucle principal: esta función se ejecuta en el hilo principal.
    let box = MainActor.assumeIsolated {
        TapResult(value: SystemKeyTap.shared.handle(type: type, event: event))
    }
    return box.value
}

private struct TapResult: @unchecked Sendable {
    let value: Unmanaged<CGEvent>?
}


/// Atajos globales de macOS («symbolic hotkeys»): Comando-Tabulador,
/// Comando-Espacio, Control con flechas (Mission Control y escritorios),
/// Launchpad… El servidor de ventanas los atiende antes que cualquier
/// captura de teclado, así que mientras el teclado está en Windows se
/// desactivan y después se restauran tal como estaban. Es la misma técnica
/// que usan otras apps de código abierto (por ejemplo, AltTab).
@MainActor
enum SymbolicHotKeys {
    /// Identificadores de los atajos que Windows necesita.
    static let ids: [Int32] = [
        1, 2, 6,                    // Comando-Tab, Comando-Mayúsculas-Tab, Comando-º
        32, 33, 34, 35, 36, 37,     // Mission Control, ventanas de la app, Escritorio
        60, 61,                     // Control-Espacio (fuente de entrada)
        64, 65,                     // Spotlight
        79, 80, 81, 82,             // Control-flechas izquierda/derecha (escritorios)
        118, 119, 120, 121,         // Control-1…4 (ir al escritorio)
        160, 162, 163, 175, 190, 222 // Launchpad, Centro de notificaciones y otros
    ]

    private static let savedKey = "umbralDisabledSymbolicHotKeys"

    /// Desactiva los atajos que estén activos y apunta cuáles eran.
    static func disable() {
        defer {
            let n = (UserDefaults.standard.array(forKey: savedKey) ?? []).count
            Log.info("Atajos globales de macOS desactivados mientras el teclado está en Windows: \(n)")
        }
        var disabled = (UserDefaults.standard.array(forKey: savedKey) as? [NSNumber] ?? []).map(\.intValue)
        for id in ids where !disabled.contains(Int(id)) && CGSIsSymbolicHotKeyEnabled(id) {
            if CGSSetSymbolicHotKeyEnabled(id, false) == .success { disabled.append(Int(id)) }
        }
        UserDefaults.standard.set(disabled, forKey: savedKey)
    }

    /// Vuelve a activar solo los que desactivó Umbral (también al abrir la
    /// app, por si se cerró de golpe con el teclado en Windows).
    static func restore() {
        let disabled = (UserDefaults.standard.array(forKey: savedKey) as? [NSNumber] ?? []).map(\.int32Value)
        for id in disabled { _ = CGSSetSymbolicHotKeyEnabled(id, true) }
        UserDefaults.standard.removeObject(forKey: savedKey)
    }
}

// Funciones del servidor de ventanas de macOS (CoreGraphics/SkyLight).
@_silgen_name("CGSSetSymbolicHotKeyEnabled")
private func CGSSetSymbolicHotKeyEnabled(_ hotKey: Int32, _ isEnabled: Bool) -> CGError

@_silgen_name("CGSIsSymbolicHotKeyEnabled")
private func CGSIsSymbolicHotKeyEnabled(_ hotKey: Int32) -> Bool
