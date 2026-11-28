// SPDX-License-Identifier: MIT
import Foundation

/// Convierte texto en pulsaciones de tecla para "escribir" el portapapeles
/// del Mac dentro de Windows cuando el agente de Umbral aún no funciona
/// (por ejemplo, durante la instalación). Depende de la distribución de
/// teclado configurada en Windows.
public enum TextTyper {
    public struct Stroke: Equatable, Sendable {
        public var keys: [String]   // modificadores + tecla, para send-key
    }

    public enum Layout: String, Sendable {
        case spanish = "es-ES"
        case us = "en-US"

        public static func from(tag: String) -> Layout {
            tag.lowercased().hasPrefix("es") ? .spanish : .us
        }
    }

    private static func k(_ key: String, shift: Bool = false, altgr: Bool = false) -> [Stroke] {
        var keys: [String] = []
        if shift { keys.append("shift") }
        if altgr { keys.append("alt_r") }
        keys.append(key)
        return [Stroke(keys: keys)]
    }

    private static let letters = "abcdefghijklmnopqrstuvwxyz"

    public static func strokes(for ch: Character, layout: Layout) -> [Stroke]? {
        let s = String(ch)
        if s.count == 1, let scalar = s.unicodeScalars.first {
            let lower = s.lowercased()
            if letters.contains(lower), scalar.isASCII {
                return k(lower, shift: s != lower)
            }
        }
        switch ch {
        case " ": return k("spc")
        case "\n", "\r", "\r\n": return k("ret")
        case "\t": return k("tab")
        case "0", "1", "2", "3", "4", "5", "6", "7", "8", "9": return k(s)
        default: break
        }
        switch layout {
        case .us: return usStrokes(ch)
        case .spanish: return spanishStrokes(ch)
        }
    }

    private static func usStrokes(_ ch: Character) -> [Stroke]? {
        switch ch {
        case "!": return k("1", shift: true)
        case "@": return k("2", shift: true)
        case "#": return k("3", shift: true)
        case "$": return k("4", shift: true)
        case "%": return k("5", shift: true)
        case "^": return k("6", shift: true)
        case "&": return k("7", shift: true)
        case "*": return k("8", shift: true)
        case "(": return k("9", shift: true)
        case ")": return k("0", shift: true)
        case "-": return k("minus")
        case "_": return k("minus", shift: true)
        case "=": return k("equal")
        case "+": return k("equal", shift: true)
        case "[": return k("bracket_left")
        case "{": return k("bracket_left", shift: true)
        case "]": return k("bracket_right")
        case "}": return k("bracket_right", shift: true)
        case "\\": return k("backslash")
        case "|": return k("backslash", shift: true)
        case ";": return k("semicolon")
        case ":": return k("semicolon", shift: true)
        case "'": return k("apostrophe")
        case "\"": return k("apostrophe", shift: true)
        case ",": return k("comma")
        case "<": return k("comma", shift: true)
        case ".": return k("dot")
        case ">": return k("dot", shift: true)
        case "/": return k("slash")
        case "?": return k("slash", shift: true)
        case "`": return k("grave_accent")
        case "~": return k("grave_accent", shift: true)
        default: return nil
        }
    }

    // Distribución "Español (España, internacional)" de Windows.
    private static func spanishStrokes(_ ch: Character) -> [Stroke]? {
        let acute = Stroke(keys: ["apostrophe"])           // tecla muerta ´
        let diaeresis = Stroke(keys: ["shift", "apostrophe"]) // tecla muerta ¨
        let grave = Stroke(keys: ["bracket_left"])         // tecla muerta `
        switch ch {
        case "ñ": return k("semicolon")
        case "Ñ": return k("semicolon", shift: true)
        case "ç": return k("backslash")
        case "Ç": return k("backslash", shift: true)
        case "á": return [acute] + k("a")
        case "é": return [acute] + k("e")
        case "í": return [acute] + k("i")
        case "ó": return [acute] + k("o")
        case "ú": return [acute] + k("u")
        case "Á": return [acute] + k("a", shift: true)
        case "É": return [acute] + k("e", shift: true)
        case "Í": return [acute] + k("i", shift: true)
        case "Ó": return [acute] + k("o", shift: true)
        case "Ú": return [acute] + k("u", shift: true)
        case "ü": return [diaeresis] + k("u")
        case "Ü": return [diaeresis] + k("u", shift: true)
        case "à": return [grave] + k("a")
        case "è": return [grave] + k("e")
        case "ò": return [grave] + k("o")
        case "!": return k("1", shift: true)
        case "\"": return k("2", shift: true)
        case "·": return k("3", shift: true)
        case "$": return k("4", shift: true)
        case "%": return k("5", shift: true)
        case "&": return k("6", shift: true)
        case "/": return k("7", shift: true)
        case "(": return k("8", shift: true)
        case ")": return k("9", shift: true)
        case "=": return k("0", shift: true)
        case "'": return k("minus")
        case "?": return k("minus", shift: true)
        case "¡": return k("equal")
        case "¿": return k("equal", shift: true)
        case "+": return k("bracket_right")
        case "*": return k("bracket_right", shift: true)
        case ",": return k("comma")
        case ";": return k("comma", shift: true)
        case ".": return k("dot")
        case ":": return k("dot", shift: true)
        case "-": return k("slash")
        case "_": return k("slash", shift: true)
        case "<": return k("less")
        case ">": return k("less", shift: true)
        case "º": return k("grave_accent")
        case "ª": return k("grave_accent", shift: true)
        case "|": return k("1", altgr: true)
        case "@": return k("2", altgr: true)
        case "#": return k("3", altgr: true)
        case "~": return k("4", altgr: true)
        case "€": return k("5", altgr: true)
        case "¬": return k("6", altgr: true)
        case "\\": return k("grave_accent", altgr: true)
        case "[": return k("bracket_left", altgr: true)
        case "]": return k("bracket_right", altgr: true)
        case "{": return k("apostrophe", altgr: true)
        case "}": return k("backslash", altgr: true)
        // Teclas muertas seguidas de espacio producen el carácter suelto.
        case "´": return [acute] + k("spc")
        case "`": return [grave] + k("spc")
        case "^": return [Stroke(keys: ["shift", "bracket_left"])] + k("spc")
        default: return nil
        }
    }

    /// Convierte un texto completo. Devuelve las pulsaciones y los
    /// caracteres que no se pudieron representar.
    public static func plan(_ text: String, layout: Layout) -> (strokes: [Stroke], unsupported: Int) {
        var out: [Stroke] = []
        var bad = 0
        for ch in text {
            if let s = strokes(for: ch, layout: layout) { out += s } else { bad += 1 }
        }
        return (out, bad)
    }
}
