// SPDX-License-Identifier: MIT
import Foundation

/// Convierte temporalmente Bloq Mayús en la tecla Insertar con `hidutil`
/// mientras el teclado está en Windows. Así Bloq Mayús funciona como la
/// tecla del lector de pantalla (NVDA, JAWS, Narrador) pudiéndose mantener
/// pulsada, cosa que macOS no permite con Bloq Mayús normal.
///
/// La reasignación anterior del usuario se guarda y se restaura al salir de
/// Windows, al cerrar Umbral o, si Umbral se cerró de forma inesperada, en
/// el siguiente arranque. Un reinicio del Mac también la anula.
public final class KeyboardRemapper: @unchecked Sendable {
    public static let shared = KeyboardRemapper()

    static let hidutil = "/usr/bin/hidutil"
    static let capsLockUsage: UInt64 = 0x700000039
    static let insertUsage: UInt64 = 0x700000049
    private let defaultsKey = "UmbralSavedUserKeyMapping"
    private let activeKey = "UmbralRemapActive"
    private let lock = NSLock()
    private(set) public var isActive = false

    /// JSON de la propiedad UserKeyMapping para Bloq Mayús → Insertar.
    public static func mappingJSON(preserving existing: [[String: UInt64]]) -> String {
        var entries = existing.filter { $0["HIDKeyboardModifierMappingSrc"] != capsLockUsage }
        entries.append(["HIDKeyboardModifierMappingSrc": capsLockUsage, "HIDKeyboardModifierMappingDst": insertUsage])
        return encode(entries)
    }

    static func encode(_ entries: [[String: UInt64]]) -> String {
        let items = entries.map { e -> String in
            let src = e["HIDKeyboardModifierMappingSrc"] ?? 0
            let dst = e["HIDKeyboardModifierMappingDst"] ?? 0
            return "{\"HIDKeyboardModifierMappingSrc\":\(src),\"HIDKeyboardModifierMappingDst\":\(dst)}"
        }
        return "{\"UserKeyMapping\":[\(items.joined(separator: ","))]}"
    }

    /// Interpreta la salida de `hidutil property --get UserKeyMapping`, que
    /// tiene un formato parecido a un plist antiguo:
    /// `( { HIDKeyboardModifierMappingDst = 30064771145; HIDKeyboardModifierMappingSrc = 30064771129; } )`
    public static func parseExisting(_ output: String) -> [[String: UInt64]] {
        var result: [[String: UInt64]] = []
        let blocks = output.components(separatedBy: "{").dropFirst()
        for block in blocks {
            var entry: [String: UInt64] = [:]
            for key in ["HIDKeyboardModifierMappingSrc", "HIDKeyboardModifierMappingDst"] {
                if let r = block.range(of: key) {
                    let rest = block[r.upperBound...]
                    let digits = rest.drop(while: { !$0.isNumber }).prefix(while: { $0.isNumber || $0 == "x" || $0.isHexDigit })
                    let text = String(digits)
                    let value = text.hasPrefix("0x") ? UInt64(text.dropFirst(2), radix: 16) : UInt64(text)
                    if let value { entry[key] = value }
                }
            }
            if entry.count == 2 { result.append(entry) }
        }
        return result
    }

    public func activate() async {
        lock.lock()
        if isActive { lock.unlock(); return }
        isActive = true
        lock.unlock()
        let current = (try? await Shell.run(Self.hidutil, ["property", "--get", "UserKeyMapping"]))?.stdout ?? ""
        let existing = Self.parseExisting(current)
        UserDefaults.standard.set(Self.encode(existing), forKey: defaultsKey)
        UserDefaults.standard.set(true, forKey: activeKey)
        let json = Self.mappingJSON(preserving: existing)
        if let r = try? await Shell.run(Self.hidutil, ["property", "--set", json]), r.succeeded {
            Log.info("Bloq Mayús reasignado a Insertar")
        } else {
            Log.warn("No se pudo reasignar Bloq Mayús")
        }
    }

    public func deactivate() async {
        lock.lock()
        let wasActive = isActive
        isActive = false
        lock.unlock()
        guard wasActive || UserDefaults.standard.bool(forKey: activeKey) else { return }
        let saved = UserDefaults.standard.string(forKey: defaultsKey) ?? "{\"UserKeyMapping\":[]}"
        _ = try? await Shell.run(Self.hidutil, ["property", "--set", saved])
        UserDefaults.standard.set(false, forKey: activeKey)
        Log.info("Teclado del Mac restaurado")
    }

    /// Restaura el teclado si Umbral se cerró de forma inesperada.
    public func recoverIfNeeded() async {
        if UserDefaults.standard.bool(forKey: activeKey) { await deactivate() }
    }

    /// Versión síncrona para `applicationWillTerminate`.
    public func deactivateSynchronously() {
        guard isActive || UserDefaults.standard.bool(forKey: activeKey) else { return }
        let saved = UserDefaults.standard.string(forKey: defaultsKey) ?? "{\"UserKeyMapping\":[]}"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: Self.hidutil)
        p.arguments = ["property", "--set", saved]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
        isActive = false
        UserDefaults.standard.set(false, forKey: activeKey)
    }
}
