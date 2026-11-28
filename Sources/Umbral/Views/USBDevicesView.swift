// SPDX-License-Identifier: MIT
import SwiftUI
import UmbralCore

/// Envío de dispositivos USB a Windows (experimental). Las líneas braille
/// se marcan y piden confirmación para no dejar a VoiceOver sin braille.
@MainActor
struct USBDevicesView: View {
    @ObservedObject var machine: MachineController
    @Environment(\.dismiss) private var dismiss
    @State private var devices: [USBDevice] = []
    @State private var selection: String?
    @State private var confirmBraille: USBDevice?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.tr("usb.title")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(L10n.tr("usb.help")).font(.callout).foregroundStyle(.secondary)
            List(selection: $selection) {
                ForEach(devices) { d in
                    Text(d.spokenDescription + (d.isLikelyBrailleDisplay ? " — " + L10n.tr("usb.braille") : ""))
                        .tag(d.id)
                }
            }
            .accessibilityLabel(L10n.tr("usb.list"))
            .frame(minHeight: 200)
            HStack {
                Button(L10n.tr("usb.refresh")) { devices = USBDeviceEnumerator.list() }
                Button(L10n.tr("usb.attach")) {
                    guard let d = selected else { return }
                    if d.isLikelyBrailleDisplay { confirmBraille = d } else { Task { await machine.attachUSB(d) } }
                }
                .disabled(selected == nil || !machine.isRunning)
                Button(L10n.tr("usb.detach")) { if let d = selected { Task { await machine.detachUSB(d) } } }
                    .disabled(selected == nil || !machine.isRunning)
                Spacer()
                Button(L10n.tr("common.close")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 560, height: 440)
        .onAppear { devices = USBDeviceEnumerator.list() }
        .alert(item: $confirmBraille) { d in
            Alert(title: Text(L10n.tr("usb.braille.confirm %@", d.spokenDescription)),
                  message: Text(L10n.tr("usb.braille.message")),
                  primaryButton: .destructive(Text(L10n.tr("usb.attach"))) { Task { await machine.attachUSB(d) } },
                  secondaryButton: .cancel(Text(L10n.tr("common.cancel"))))
        }
    }

    private var selected: USBDevice? { devices.first { $0.id == selection } }
}
