// SPDX-License-Identifier: MIT
import Foundation

/// Convierte errores del sistema (sobre todo de red) en mensajes
/// comprensibles en el idioma de la interfaz, con lo que el usuario puede hacer.
public enum ErrorDescriber {
    public static func describe(_ error: Error) -> String {
        let ns = error as NSError
        guard ns.domain == NSURLErrorDomain else { return error.localizedDescription }
        let host = (ns.userInfo[NSURLErrorFailingURLErrorKey] as? URL)?.host
            ?? (ns.userInfo[NSURLErrorFailingURLStringErrorKey] as? String).flatMap { URL(string: $0)?.host }
            ?? "?"
        switch ns.code {
        case NSURLErrorAppTransportSecurityRequiresSecureConnection:
            return L10n.tr("neterror.insecure %@", host)
        case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
            return L10n.tr("neterror.offline")
        case NSURLErrorTimedOut:
            return L10n.tr("neterror.timeout %@", host)
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed, NSURLErrorCannotConnectToHost:
            return L10n.tr("neterror.host %@", host)
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted,
             NSURLErrorServerCertificateHasBadDate, NSURLErrorServerCertificateNotYetValid,
             NSURLErrorServerCertificateHasUnknownRoot:
            return L10n.tr("neterror.tls %@", host)
        case NSURLErrorCancelled:
            return L10n.tr("error.download.cancelled")
        default:
            return L10n.tr("neterror.generic %@ %ld", host, ns.code)
        }
    }
}
