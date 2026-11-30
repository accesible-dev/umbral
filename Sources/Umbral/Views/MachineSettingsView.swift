// SPDX-License-Identifier: MIT
import SwiftUI
import UmbralCore

/// Configuración de una máquina: básica y avanzada.
@MainActor
struct MachineSettingsView: View {
    @ObservedObject var machine: MachineController
    @Environment(\.dismiss) private var dismiss
    @State private var draft: VMConfiguration
    @State private var newDiskGB: Int
    @State private var showAdvanced = false
    @State private var newHostPort = ""
    @State private var newGuestPort = ""
    @State private var errors: [String] = []
    private let host = HostResources.current()

    init(machine: MachineController) {
        self.machine = machine
        _draft = State(initialValue: machine.config)
        _newDiskGB = State(initialValue: machine.config.diskGB)
    }

    private var locked: Bool { machine.isActive }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.tr("settings.title %@", machine.name))
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .padding([.top, .horizontal], 20)
            if locked {
                Text(L10n.tr("settings.locked"))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 20)
            }
            Form {
                Section(L10n.tr("settings.basic")) {
                    TextField(L10n.tr("wizard.account.machineName"), text: $draft.name)
                    Stepper(value: $draft.cpuCount, in: ConfigurationValidator.minCPU...max(2, host.cpuCount - 1)) {
                        Text(L10n.tr("wizard.resources.cpu %ld", draft.cpuCount))
                    }
                    .accessibilityValue(L10n.tr("wizard.resources.cpu %ld", draft.cpuCount))
                    .disabled(locked)
                    Stepper(value: $draft.memoryMB, in: 4096...max(4096, host.memoryMB - 4096), step: 2048) {
                        Text(L10n.tr("wizard.resources.memory %ld", draft.memoryMB / 1024))
                    }
                    .accessibilityValue(L10n.tr("wizard.resources.memory %ld", draft.memoryMB / 1024))
                    .disabled(locked)
                    Stepper(value: $newDiskGB, in: machine.config.diskGB...ConfigurationValidator.maxDiskGB, step: 8) {
                        Text(L10n.tr("wizard.resources.disk %ld", newDiskGB))
                    }
                    .accessibilityValue(L10n.tr("wizard.resources.disk %ld", newDiskGB))
                    .accessibilityHint(L10n.tr("settings.disk.hint"))
                    .disabled(locked)
                    Toggle(L10n.tr("settings.clipboard"), isOn: $draft.clipboardSharing)
                    Toggle(L10n.tr("settings.fileSharing"), isOn: $draft.fileSharing)
                    Toggle(L10n.tr("settings.audio"), isOn: $draft.audioEnabled).disabled(locked)
                    Toggle(L10n.tr("settings.microphone"), isOn: $draft.microphoneEnabled)
                        .disabled(locked || !draft.audioEnabled)
                        .accessibilityHint(L10n.tr("settings.microphone.help"))
                    Toggle(L10n.tr("settings.network"), isOn: $draft.networkEnabled).disabled(locked)
                }

                Section(L10n.tr("settings.startup")) {
                    Toggle(L10n.tr("settings.autoStart"), isOn: $draft.autoStart)
                    Toggle(L10n.tr("settings.rollback"), isOn: $draft.rollbackMode).disabled(locked)
                    Text(L10n.tr("settings.rollback.help")).font(.callout).foregroundStyle(.secondary)
                    // Menú en lugar de botones +/-: más fácil con VoiceOver y con el ratón.
                    Picker(L10n.tr("settings.autoSnapshots.label"), selection: $draft.autoSnapshotsKeep) {
                        Text(L10n.tr("settings.autoSnapshots.off")).tag(0)
                        ForEach([1, 2, 3, 5, 10], id: \.self) { n in
                            Text(L10n.tr("settings.autoSnapshots %ld", n)).tag(n)
                        }
                    }
                    Text(L10n.tr("settings.autoSnapshots.help")).font(.callout).foregroundStyle(.secondary)
                }

                Section(L10n.tr("settings.keyboard")) {
                    Toggle(L10n.tr("settings.capsInsert"), isOn: $draft.capsLockAsInsert)
                    Text(L10n.tr("settings.capsInsert.help")).font(.callout).foregroundStyle(.secondary)
                    Picker(L10n.tr("settings.keyLayout"), selection: $draft.keyLayout) {
                        ForEach(KeyLayout.allCases, id: \.self) { Text($0.localizedName).tag($0) }
                    }
                    Text(L10n.tr("settings.keyLayout.help")).font(.callout).foregroundStyle(.secondary)
                    Picker(L10n.tr("settings.layout"), selection: $draft.keyboardLayout) {
                        ForEach(WindowsLanguage.all) { Text($0.localizedName).tag($0.tag) }
                    }
                }

                DisclosureGroup(L10n.tr("settings.advanced"), isExpanded: $showAdvanced) {
                    Picker(L10n.tr("settings.display"), selection: $draft.displayMode) {
                        ForEach(DisplayMode.allCases, id: \.self) { Text($0.localizedName).tag($0) }
                    }
                    .disabled(locked)
                    Toggle(L10n.tr("settings.tpm"), isOn: $draft.tpmEnabled).disabled(locked)
                    Picker(L10n.tr("settings.soundCard"), selection: $draft.soundCard) {
                        ForEach(SoundCard.allCases, id: \.self) { Text($0.localizedName).tag($0) }
                    }
                    .disabled(locked || !draft.audioEnabled)
                    .accessibilityHint(L10n.tr("settings.soundCard.help"))
                    Stepper(value: $draft.audioBufferMs, in: 5...200, step: 5) {
                        Text(L10n.tr("settings.audioBuffer %ld", draft.audioBufferMs))
                    }
                    .accessibilityValue(L10n.tr("settings.audioBuffer %ld", draft.audioBufferMs))
                    .disabled(locked)
                    Stepper(value: $draft.exchangeDiskGB, in: 1...256) {
                        Text(L10n.tr("settings.exchangeSize %ld", draft.exchangeDiskGB))
                    }
                    .accessibilityValue(L10n.tr("settings.exchangeSize %ld", draft.exchangeDiskGB))

                    Text(L10n.tr("settings.ports")).font(.headline).accessibilityAddTraits(.isHeader)
                    ForEach(draft.portForwards) { fwd in
                        HStack {
                            Text(L10n.tr("settings.port.item %ld %ld", Int(fwd.hostPort), Int(fwd.guestPort)))
                            Spacer()
                            Button(L10n.tr("common.remove")) {
                                draft.portForwards.removeAll { $0.id == fwd.id }
                            }
                            .accessibilityLabel(L10n.tr("settings.port.remove %ld", Int(fwd.hostPort)))
                        }
                    }
                    HStack {
                        TextField(L10n.tr("settings.port.host"), text: $newHostPort)
                        TextField(L10n.tr("settings.port.guest"), text: $newGuestPort)
                        Button(L10n.tr("common.add")) { addPort() }
                    }
                    .disabled(locked)
                    Button(L10n.tr("settings.port.rdp")) {
                        newHostPort = "3390"; newGuestPort = "3389"; addPort()
                    }
                    .disabled(locked)
                }

                if !errors.isEmpty {
                    Section {
                        ForEach(errors, id: \.self) { Text($0).foregroundStyle(.red) }
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                Button(L10n.tr("common.cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(L10n.tr("common.save")) { save() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 600, height: 620)
    }

    private func addPort() {
        guard let h = UInt16(newHostPort), let g = UInt16(newGuestPort), h >= 1024 else {
            errors = [L10n.tr("validation.port")]
            Announcer.shared.say(errors[0], kind: .error)
            return
        }
        if draft.portForwards.contains(where: { $0.hostPort == h }) { return }
        draft.portForwards.append(PortForward(hostPort: h, guestPort: g))
        Announcer.shared.say(L10n.tr("settings.port.item %ld %ld", Int(h), Int(g)))
        newHostPort = ""
        newGuestPort = ""
    }

    private func save() {
        var issues = ConfigurationValidator.validate(draft, host: host)
        // El usuario y el nombre del equipo ya están en Windows; no se validan aquí.
        issues.removeAll { $0 == .userNameInvalid || $0 == .computerNameInvalid }
        errors = issues.map(\.message)
        guard errors.isEmpty else {
            Announcer.shared.say(errors.joined(separator: ". "), kind: .error)
            return
        }
        let d = draft
        machine.update { c in
            c.name = d.name
            c.clipboardSharing = d.clipboardSharing
            c.capsLockAsInsert = d.capsLockAsInsert
            c.keyLayout = d.keyLayout
            c.keyboardLayout = d.keyboardLayout
            c.exchangeDiskGB = d.exchangeDiskGB
            c.fileSharing = d.fileSharing
            c.autoStart = d.autoStart
            c.autoSnapshotsKeep = d.autoSnapshotsKeep
            if !machine.isActive {
                c.rollbackMode = d.rollbackMode
                c.microphoneEnabled = d.microphoneEnabled
                c.cpuCount = d.cpuCount
                c.memoryMB = d.memoryMB
                c.audioEnabled = d.audioEnabled
                c.networkEnabled = d.networkEnabled
                c.displayMode = d.displayMode
                c.tpmEnabled = d.tpmEnabled
                c.audioBufferMs = d.audioBufferMs
                c.soundCard = d.soundCard
                c.portForwards = d.portForwards
            }
        }
        if newDiskGB > machine.config.diskGB && !machine.isActive {
            let gb = newDiskGB
            Task { await machine.resizeDisk(toGB: gb) }
        }
        Announcer.shared.say(L10n.tr("settings.saved"), kind: .success)
        dismiss()
    }
}
