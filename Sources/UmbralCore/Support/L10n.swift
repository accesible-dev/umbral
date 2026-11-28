// SPDX-License-Identifier: MIT
import Foundation

/// Acceso a las cadenas traducidas.
///
/// Las tablas `Localizable.strings` (es y en) se copian en
/// `Umbral.app/Contents/Resources/<idioma>.lproj` durante el empaquetado,
/// por eso se buscan siempre en `Bundle.main`. En las pruebas
/// unitarias, donde no existen, se devuelve la propia clave.
public enum L10n {
    public static func tr(_ key: String) -> String {
        NSLocalizedString(key, tableName: nil, bundle: .main, value: key, comment: "")
    }

    public static func tr(_ key: String, _ args: CVarArg...) -> String {
        let format = NSLocalizedString(key, tableName: nil, bundle: .main, value: key, comment: "")
        return String(format: format, locale: Locale.current, arguments: args)
    }

    /// Idioma preferido de la interfaz: "es" o "en".
    public static var interfaceLanguage: String {
        let preferred = Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "es"
        return preferred.hasPrefix("en") ? "en" : "es"
    }
}
