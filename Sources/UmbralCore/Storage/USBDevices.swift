// SPDX-License-Identifier: MIT
import Foundation
import IOKit

/// Dispositivo USB conectado al Mac.
public struct USBDevice: Identifiable, Hashable, Sendable {
    public var id: String { "\(vendorID):\(productID):\(locationID)" }
    public var name: String
    public var vendor: String
    public var vendorID: Int
    public var productID: Int
    public var locationID: Int
    public var deviceClass: Int

    /// Las líneas braille nunca se envían a Windows sin confirmación
    /// explícita, para que VoiceOver no pierda la pantalla braille.
    public var isLikelyBrailleDisplay: Bool {
        let brailleVendors: Set<Int> = [
            0x0F4E, // Freedom Scientific
            0x1C71, // HumanWare
            0x0798, // Optelec
            0x0904, // Baum
            0x1FE4, // HIMS / Hedo
            0x0452, // Handy Tech (algunos)
            0x1209  // Orbit / pid.codes (algunos)
        ]
        let text = (name + " " + vendor).lowercased()
        return brailleVendors.contains(vendorID) || text.contains("braille") || text.contains("focus")
            || text.contains("brailliant") || text.contains("orbit")
    }

    /// Dispositivos que no se deben mostrar (concentradores, controladores internos).
    public var isHubOrInternal: Bool { deviceClass == 9 || name.lowercased().contains("hub") }

    public var spokenDescription: String {
        let base = name.isEmpty ? L10n.tr("usb.unknown") : name
        return vendor.isEmpty ? base : "\(base), \(vendor)"
    }
}

/// Lista los dispositivos USB con IOKit.
public enum USBDeviceEnumerator {
    public static func list() -> [USBDevice] {
        var result: [USBDevice] = []
        guard let matching = IOServiceMatching("IOUSBHostDevice") else { return [] }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            func prop(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            let name = (prop("USB Product Name") as? String) ?? (prop("kUSBProductString") as? String) ?? ""
            let vendor = (prop("USB Vendor Name") as? String) ?? (prop("kUSBVendorString") as? String) ?? ""
            let vid = (prop("idVendor") as? NSNumber)?.intValue ?? 0
            let pid = (prop("idProduct") as? NSNumber)?.intValue ?? 0
            let loc = (prop("locationID") as? NSNumber)?.intValue ?? 0
            let cls = (prop("bDeviceClass") as? NSNumber)?.intValue ?? 0
            let device = USBDevice(name: name, vendor: vendor, vendorID: vid, productID: pid,
                                   locationID: loc, deviceClass: cls)
            if !device.isHubOrInternal, vid != 0 { result.append(device) }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return result.sorted { $0.name < $1.name }
    }
}
