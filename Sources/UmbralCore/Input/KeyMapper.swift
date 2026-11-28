// SPDX-License-Identifier: MIT
import Foundation

/// Traducción de los códigos de tecla virtuales de macOS (los de
/// `NSEvent.keyCode`, independientes de la distribución del teclado) a
/// los códigos `qcode` de QEMU. La correspondencia es por posición física,
/// igual que la de la interfaz cocoa de QEMU, de modo que la distribución
/// la decide Windows (por ejemplo, Español - España).
public enum KeyMapper {
    public static let table: [UInt16: String] = [
        0x00: "a", 0x01: "s", 0x02: "d", 0x03: "f", 0x04: "h", 0x05: "g",
        0x06: "z", 0x07: "x", 0x08: "c", 0x09: "v", 0x0A: "less", 0x0B: "b",
        0x0C: "q", 0x0D: "w", 0x0E: "e", 0x0F: "r", 0x10: "y", 0x11: "t",
        0x12: "1", 0x13: "2", 0x14: "3", 0x15: "4", 0x16: "6", 0x17: "5",
        0x18: "equal", 0x19: "9", 0x1A: "7", 0x1B: "minus", 0x1C: "8", 0x1D: "0",
        0x1E: "bracket_right", 0x1F: "o", 0x20: "u", 0x21: "bracket_left",
        0x22: "i", 0x23: "p", 0x24: "ret", 0x25: "l", 0x26: "j",
        0x27: "apostrophe", 0x28: "k", 0x29: "semicolon", 0x2A: "backslash",
        0x2B: "comma", 0x2C: "slash", 0x2D: "n", 0x2E: "m", 0x2F: "dot",
        0x30: "tab", 0x31: "spc", 0x32: "grave_accent", 0x33: "backspace",
        0x35: "esc",
        0x36: "meta_r", 0x37: "meta_l", 0x38: "shift", 0x39: "caps_lock",
        0x3A: "alt", 0x3B: "ctrl", 0x3C: "shift_r", 0x3D: "alt_r", 0x3E: "ctrl_r",
        0x40: "f17",
        0x41: "kp_decimal", 0x43: "kp_multiply", 0x45: "kp_add", 0x47: "num_lock",
        0x4B: "kp_divide", 0x4C: "kp_enter", 0x4E: "kp_subtract", 0x51: "kp_equals",
        0x52: "kp_0", 0x53: "kp_1", 0x54: "kp_2", 0x55: "kp_3", 0x56: "kp_4",
        0x57: "kp_5", 0x58: "kp_6", 0x59: "kp_7", 0x5B: "kp_8", 0x5C: "kp_9",
        0x5D: "yen", 0x5E: "ro", 0x5F: "kp_comma",
        0x60: "f5", 0x61: "f6", 0x62: "f7", 0x63: "f3", 0x64: "f8", 0x65: "f9",
        0x67: "f11", 0x69: "f13", 0x6A: "f16", 0x6B: "f14", 0x6D: "f10",
        0x6E: "compose", 0x6F: "f12", 0x71: "f15",
        0x72: "insert",       // Help (o Bloq Mayús reasignado): Insertar
        0x73: "home", 0x74: "pgup", 0x75: "delete", 0x76: "f4", 0x77: "end",
        0x78: "f2", 0x79: "pgdn", 0x7A: "f1",
        0x7B: "left", 0x7C: "right", 0x7D: "down", 0x7E: "up"
    ]

    /// Teclas modificadoras (llegan como `flagsChanged`, no como `keyDown`).
    public static let modifierKeyCodes: Set<UInt16> = [0x36, 0x37, 0x38, 0x39, 0x3A, 0x3B, 0x3C, 0x3D, 0x3E, 0x3F]

    /// - Parameter commandAsWindows: si es falso, Comando se envía como Alt
    ///   y Opción como tecla Windows (distribución de teclado de PC).
    public static func qcode(for keyCode: UInt16, commandAsWindows: Bool = true) -> String? {
        guard let code = table[keyCode] else { return nil }
        if !commandAsWindows {
            switch code {
            case "meta_l": return "alt"
            case "meta_r": return "alt_r"
            case "alt": return "meta_l"
            case "alt_r": return "meta_r"
            default: break
            }
        }
        return code
    }
}

/// Atajo de teclado configurable (código de tecla + modificadores).
public struct KeyChord: Codable, Hashable, Sendable {
    public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)
    }

    public var keyCode: UInt16
    public var modifiers: Modifiers

    public init(keyCode: UInt16, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Control + Comando + Escape: devolver el teclado al Mac.
    public static let defaultRelease = KeyChord(keyCode: 0x35, modifiers: [.control, .command])
    /// Control + Comando + E: llevar el teclado a Windows desde la consola.
    public static let defaultCapture = KeyChord(keyCode: 0x0E, modifiers: [.control, .command])

    /// Nombre hablado, p. ej. "Control Comando Escape".
    public var spokenName: String {
        var parts: [String] = []
        if modifiers.contains(.control) { parts.append(L10n.tr("key.control")) }
        if modifiers.contains(.option) { parts.append(L10n.tr("key.option")) }
        if modifiers.contains(.shift) { parts.append(L10n.tr("key.shift")) }
        if modifiers.contains(.command) { parts.append(L10n.tr("key.command")) }
        parts.append(KeyChord.keyName(keyCode))
        return parts.joined(separator: " ")
    }

    /// Un atajo seguro debe tener al menos dos modificadores y no usar
    /// Control + Opción (reservado para VoiceOver).
    public var isSafeAsGlobalShortcut: Bool {
        let count = [Modifiers.control, .option, .shift, .command].filter { modifiers.contains($0) }.count
        if modifiers.contains(.control) && modifiers.contains(.option) { return false }
        return count >= 2 && !KeyMapper.modifierKeyCodes.contains(keyCode)
    }

    public static func keyName(_ code: UInt16) -> String {
        switch code {
        case 0x35: return L10n.tr("key.escape")
        case 0x24: return L10n.tr("key.return")
        case 0x30: return L10n.tr("key.tab")
        case 0x31: return L10n.tr("key.space")
        case 0x33: return L10n.tr("key.delete")
        case 0x7B: return L10n.tr("key.left")
        case 0x7C: return L10n.tr("key.right")
        case 0x7D: return L10n.tr("key.down")
        case 0x7E: return L10n.tr("key.up")
        default:
            if let q = KeyMapper.table[code] {
                if q.count == 1 { return q.uppercased() }
                if q.hasPrefix("f"), Int(q.dropFirst()) != nil { return q.uppercased() }
                return q
            }
            return String(format: "0x%02X", code)
        }
    }
}
