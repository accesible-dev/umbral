// SPDX-License-Identifier: MIT
import AppKit
import UmbralCore

/// Vista que recibe el teclado y lo reenvía a Windows.
///
/// - Sin capturar: funciona como una vista normal de macOS; VoiceOver la
///   lee como "Pantalla de Windows" con su estado. El atajo de captura
///   (por defecto Control-Comando-E) envía el teclado a Windows.
/// - Capturado: todas las teclas, incluidas las combinaciones con Comando
///   (que llega como tecla Windows), van a Windows. Solo el atajo de
///   liberación (por defecto Control-Comando-Escape) vuelve al Mac.
///
/// macOS se reserva algunas combinaciones (Comando-Tab, Comando-Espacio,
/// Control-flechas de Mission Control, Comando-F5 de VoiceOver); esas
/// siguen funcionando en el Mac, lo que garantiza poder salir siempre.
@MainActor
final class KeyCaptureView: NSView {
    weak var machine: MachineController?
    var onCaptureChanged: ((Bool) -> Void)?
    var guestScreenSize: NSSize = .zero
    private(set) var isCaptured = false
    /// El teclado volvió al Mac sin que la persona lo pidiera (otra ventana,
    /// Launchpad, una tecla de función del Mac…): se recupera al volver.
    var releasedByFocusLoss = false
    /// La imagen ocupa toda la vista (pantalla completa, estirada).
    var fillsWholeView = false
    /// Avisa de que el teclado ha vuelto al Mac sin pedirlo.
    var onFocusLost: (() -> Void)?
    private var modifierDown: [UInt16: Bool] = [:]

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(L10n.tr("console.view.label"))
        setAccessibilityHelp(L10n.tr("console.view.help"))
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    // MARK: Arrastrar archivos a Windows

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        machine?.config.fileSharing == true ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                         options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty, let machine else { return false }
        machine.sendFilesToWindows(urls)
        return true
    }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        return ok
    }

    override func resignFirstResponder() -> Bool {
        if isCaptured {
            release(announce: false)
            releasedByFocusLoss = true
            onFocusLost?()
        }
        return super.resignFirstResponder()
    }

    // MARK: Captura

    func capture() {
        guard let machine else { return }
        guard machine.isRunning else {
            Announcer.shared.say(L10n.tr("announce.needsRunning"), kind: .warning)
            return
        }
        window?.makeFirstResponder(self)
        isCaptured = true
        releasedByFocusLoss = false
        modifierDown.removeAll()
        if machine.config.capsLockAsInsert {
            Task { await KeyboardRemapper.shared.activate() }
        }
        onCaptureChanged?(true)
        // Primero se apaga VoiceOver (con Comando-F5 simulado) y después se
        // empieza a capturar, para que la captura no se quede esa pulsación.
        VoiceOverSwitch.shared.keyboardToWindows()
        if Preferences.shared.captureSystemShortcuts {
            SystemKeyTap.shared.start(for: self)
        }
        let message = L10n.tr("console.captured %@", Preferences.shared.releaseChord.spokenName)
        if VoiceOverSwitch.shared.turnedOffByUmbral {
            // Se espera a que VoiceOver termine de apagarse: el aviso sale
            // entonces con la voz de Umbral.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                Announcer.shared.say(message + " " + L10n.tr("console.voAutoOff"), kind: .success)
            }
        } else {
            let voHint = NSWorkspace.shared.isVoiceOverEnabled ? " " + L10n.tr("console.voHint") : ""
            Announcer.shared.say(message + voHint, kind: .success)
        }
    }

    func release(announce: Bool = true) {
        guard isCaptured else { return }
        isCaptured = false
        releasedByFocusLoss = false
        SystemKeyTap.shared.stop()
        VoiceOverSwitch.shared.keyboardToMac()
        machine?.releaseAllKeys()
        modifierDown.removeAll()
        Task { await KeyboardRemapper.shared.deactivate() }
        onCaptureChanged?(false)
        if announce {
            let voHint = NSWorkspace.shared.isVoiceOverEnabled ? "" : " " + L10n.tr("console.voOnHint")
            Announcer.shared.say(L10n.tr("console.released") + voHint, kind: .success)
        }
    }

    private func modifiers(of event: NSEvent) -> KeyChord.Modifiers {
        var m: KeyChord.Modifiers = []
        let f = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if f.contains(.control) { m.insert(.control) }
        if f.contains(.option) { m.insert(.option) }
        if f.contains(.shift) { m.insert(.shift) }
        if f.contains(.command) { m.insert(.command) }
        return m
    }

    private func matches(_ event: NSEvent, _ chord: KeyChord) -> Bool {
        guard modifiers(of: event) == chord.modifiers else { return false }
        if event.keyCode == chord.keyCode { return true }
        // Algunos escritorios remotos (TeamViewer) envían la letra con otro
        // código de tecla; en ese caso se compara el carácter.
        if let expected = KeyMapper.qcode(for: chord.keyCode, commandAsWindows: true),
           expected.count == 1,
           let typed = event.charactersIgnoringModifiers?.lowercased(), typed == expected {
            return true
        }
        return false
    }

    /// Control-Comando-L: leer la pantalla de Windows sin soltar el teclado.
    private func isReadScreenChord(_ event: NSEvent) -> Bool {
        event.keyCode == 0x25 && modifiers(of: event) == [.control, .command]
    }

    private func qcode(_ keyCode: UInt16) -> String? {
        KeyMapper.qcode(for: keyCode, commandAsWindows: machine?.config.commandAsWindowsKey ?? true)
    }

    // MARK: Eventos de teclado

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, event.type == .keyDown else {
            return super.performKeyEquivalent(with: event)
        }
        if !isCaptured {
            // Diagnóstico: qué combinación llega (nunca se registra con el teclado capturado).
            Log.info("Consola: combinación recibida (tecla \(event.keyCode), carácter «\(event.charactersIgnoringModifiers ?? "")», modificadores \(modifiers(of: event).rawValue))")
            if matches(event, Preferences.shared.captureChord) { capture(); return true }
            return super.performKeyEquivalent(with: event)
        }
        if matches(event, Preferences.shared.releaseChord) { release(); return true }
        if isReadScreenChord(event) { machine?.readScreen(); return true }
        // Comando-F5 es de VoiceOver: no se envía a Windows.
        if SystemKeyTap.isVoiceOverToggle(event) { return true }
        // Combinaciones con Comando: AppKit no envía keyUp mientras Comando
        // está pulsado, así que se envía la pulsación completa.
        if event.modifierFlags.contains(.command), let code = qcode(event.keyCode) {
            machine?.sendKey(qcode: code, down: true)
            machine?.sendKey(qcode: code, down: false)
            return true
        }
        return false
    }

    override func keyDown(with event: NSEvent) {
        if !isCaptured {
            if !modifiers(of: event).isEmpty {
                Log.info("Consola: tecla con modificadores (tecla \(event.keyCode), modificadores \(modifiers(of: event).rawValue))")
            }
            if matches(event, Preferences.shared.captureChord) { capture(); return }
            if event.keyCode == 0x24 || event.keyCode == 0x31 {
                // Intro o espacio en la vista sin capturar: explica qué hacer.
                Announcer.shared.say(L10n.tr("console.howToCapture %@", Preferences.shared.captureChord.spokenName))
                return
            }
            super.keyDown(with: event)
            return
        }
        if matches(event, Preferences.shared.releaseChord) { release(); return }
        if isReadScreenChord(event) { machine?.readScreen(); return }
        guard let code = qcode(event.keyCode) else { return }
        machine?.sendKey(qcode: code, down: true)
    }

    override func keyUp(with event: NSEvent) {
        guard isCaptured else { super.keyUp(with: event); return }
        guard let code = qcode(event.keyCode) else { return }
        machine?.sendKey(qcode: code, down: false)
    }

    override func flagsChanged(with event: NSEvent) {
        guard isCaptured else { super.flagsChanged(with: event); return }
        let keyCode = event.keyCode
        guard let code = qcode(keyCode) else { return }
        let flags = event.modifierFlags
        let down: Bool
        switch keyCode {
        case 0x38, 0x3C: down = flags.contains(.shift) && !(modifierDown[keyCode] ?? false)
        case 0x3B, 0x3E: down = flags.contains(.control) && !(modifierDown[keyCode] ?? false)
        case 0x3A, 0x3D: down = flags.contains(.option) && !(modifierDown[keyCode] ?? false)
        case 0x37, 0x36: down = flags.contains(.command) && !(modifierDown[keyCode] ?? false)
        case 0x39:
            // Bloq Mayús sin reasignar: macOS solo avisa al cambiar el estado.
            machine?.sendKey(qcode: code, down: true)
            machine?.sendKey(qcode: code, down: false)
            return
        default:
            down = !(modifierDown[keyCode] ?? false)
        }
        modifierDown[keyCode] = down
        machine?.sendKey(qcode: code, down: down)
    }

    // MARK: Teclas que llegan por la captura de atajos del sistema

    /// Tecla recibida antes que macOS (ver `SystemKeyTap`). Devuelve `true`
    /// si se ha enviado a Windows (y macOS no debe procesarla).
    func handleTappedKey(_ event: NSEvent) -> Bool {
        guard isCaptured else { return false }
        switch event.type {
        case .keyDown:
            if matches(event, Preferences.shared.releaseChord) { release(); return true }
            if isReadScreenChord(event) { machine?.readScreen(); return true }
            if let f = SystemKeyTap.functionKey(forSpecialKeyCode: event.keyCode) {
                sendFunctionKey(f, down: true); return true
            }
            if let code = qcode(event.keyCode) { machine?.sendKey(qcode: code, down: true) }
            return true
        case .keyUp:
            if let f = SystemKeyTap.functionKey(forSpecialKeyCode: event.keyCode) {
                sendFunctionKey(f, down: false); return true
            }
            if let code = qcode(event.keyCode) { machine?.sendKey(qcode: code, down: false) }
            return true
        case .flagsChanged:
            flagsChanged(with: event)
            return true
        default:
            return false
        }
    }

    /// Tecla F (código del Mac) enviada a Windows.
    func sendFunctionKey(_ macKeyCode: UInt16, down: Bool) {
        guard isCaptured, let code = qcode(macKeyCode) else { return }
        machine?.sendKey(qcode: code, down: down)
    }

    // MARK: Ratón (ayuda visual)

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard isCaptured || event.clickCount >= 1, let machine, machine.isRunning,
              let point = imagePoint(for: event) else { return }
        Task { try? await machine.qmp?.absoluteClick(x: point.x, y: point.y) }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let machine, machine.isRunning, let point = imagePoint(for: event) else { return }
        Task { try? await machine.qmp?.absoluteClick(x: point.x, y: point.y, button: "right") }
    }

    /// Convierte el punto del clic a coordenadas absolutas de QEMU (0–32767)
    /// teniendo en cuenta que la imagen se escala manteniendo la proporción.
    private func imagePoint(for event: NSEvent) -> (x: Int, y: Int)? {
        guard guestScreenSize.width > 0, guestScreenSize.height > 0 else { return nil }
        let p = convert(event.locationInWindow, from: nil)
        if fillsWholeView {
            let rx = p.x / bounds.width, ry = 1 - p.y / bounds.height
            guard (0...1).contains(rx), (0...1).contains(ry) else { return nil }
            return (Int(rx * 32767), Int(ry * 32767))
        }
        let scale = min(bounds.width / guestScreenSize.width, bounds.height / guestScreenSize.height)
        let w = guestScreenSize.width * scale, h = guestScreenSize.height * scale
        let ox = (bounds.width - w) / 2, oy = (bounds.height - h) / 2
        let rx = (p.x - ox) / w
        let ry = 1 - (p.y - oy) / h   // AppKit tiene el origen abajo
        guard (0...1).contains(rx), (0...1).contains(ry) else { return nil }
        return (Int(rx * 32767), Int(ry * 32767))
    }

    override func accessibilityPerformPress() -> Bool {
        // VO-Espacio sobre la vista captura el teclado.
        if !isCaptured { capture() }
        return true
    }
}
