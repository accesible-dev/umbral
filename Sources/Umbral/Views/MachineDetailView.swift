// SPDX-License-Identifier: MIT
import SwiftUI
import UmbralCore

@MainActor
struct MachineDetailView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var announcer: Announcer
    @ObservedObject var machine: MachineController

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(machine.name)
                        .font(.title.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(L10n.tr("detail.state %@", machine.runState.localizedName))
                    if let busy = machine.busy {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text(busy)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            Section(L10n.tr("detail.actions")) {
                actionButtons
            }

            if machine.config.installState == .installing || machine.config.installState == .pendingInstall {
                Section(L10n.tr("detail.install")) {
                    Text(machine.installDetail.isEmpty ? L10n.tr("detail.install.waiting") : machine.installDetail)
                    Text(L10n.tr("detail.install.help"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section(L10n.tr("detail.summary")) {
                LabeledContent(L10n.tr("settings.cpu"), value: "\(machine.config.cpuCount)")
                LabeledContent(L10n.tr("settings.memory"), value: L10n.tr("unit.gb %ld", machine.config.memoryMB / 1024))
                LabeledContent(L10n.tr("settings.disk"), value: L10n.tr("unit.gb %ld", machine.config.diskGB))
                LabeledContent(L10n.tr("detail.screenReader"), value: machine.config.screenReader.localizedName)
                LabeledContent(L10n.tr("detail.agent"), value: machine.guestAgentConnected ? L10n.tr("common.connected") : L10n.tr("common.notConnected"))
            }

            Section(L10n.tr("detail.exchange")) {
                Text(exchangeDescription)
                if machine.exchangeLocation == .notCreated {
                    Button(L10n.tr("detail.exchange.create")) { Task { await machine.createExchangeDisk() } }
                } else {
                    HStack {
                        Button(L10n.tr("action.exchangeToMac")) { Task { await machine.exchangeToMac() } }
                        Button(L10n.tr("action.exchangeToWindows")) { Task { await machine.exchangeToWindows() } }
                            .disabled(!machine.isRunning)
                    }
                }
            }

            Section(L10n.tr("detail.history")) {
                if announcer.history.isEmpty {
                    Text(L10n.tr("detail.history.empty"))
                } else {
                    ForEach(announcer.history.prefix(15)) { entry in
                        Text(entry.text)
                            .accessibilityLabel("\(entry.date.formatted(date: .omitted, time: .shortened)): \(entry.text)")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(machine.name)
    }

    private var exchangeDescription: String {
        switch machine.exchangeLocation {
        case .notCreated: return L10n.tr("exchange.notCreated")
        case .detached: return L10n.tr("exchange.detached")
        case .inWindows: return L10n.tr("exchange.inWindows")
        case .onMac: return L10n.tr("exchange.onMac")
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        switch machine.runState {
        case .stopped, .failed:
            Button(L10n.tr("action.start")) { Task { await machine.start() } }
                .keyboardShortcut(.defaultAction)
            HStack {
                Button(L10n.tr("action.settings")) { model.settingsFor = machine }
                Button(L10n.tr("action.snapshots")) { model.snapshotsFor = machine }
                Button(L10n.tr("menu.delete"), role: .destructive) { model.confirmDelete(machine) }
            }
            if case let .failed(reason) = machine.runState {
                Text(reason).foregroundStyle(.red)
            }
        case .starting:
            Text(L10n.tr("state.starting"))
        case .running:
            Button(L10n.tr("action.openConsole")) { model.openConsole(for: machine) }
                .keyboardShortcut(.defaultAction)
            HStack {
                Button(L10n.tr("action.pause")) { Task { await machine.pause() } }
                Button(L10n.tr("action.shutdown")) { Task { await machine.shutdown() } }
                Button(L10n.tr("action.reset")) { model.confirmReset(machine) }
                Button(L10n.tr("action.forceStop")) { model.confirmForceStop(machine) }
            }
            HStack {
                Button(L10n.tr("action.cad")) { Task { await machine.sendCtrlAltDelete() } }
                Button(L10n.tr("action.typeClipboard")) { Task { await machine.typeClipboard() } }
                Button(L10n.tr("action.usb")) { model.usbFor = machine }
            }
            HStack {
                Button(L10n.tr("action.openApp")) { model.appsFor = machine }
                if machine.config.fileSharing {
                    Button(L10n.tr("action.sendFiles")) { machine.chooseFilesToSend() }
                        .accessibilityHint(L10n.tr("files.hint"))
                }
            }
        case .paused:
            Button(L10n.tr("action.resume")) { Task { await machine.resume() } }
                .keyboardShortcut(.defaultAction)
            Button(L10n.tr("action.shutdown")) { Task { await machine.shutdown() } }
            Button(L10n.tr("action.forceStop")) { model.confirmForceStop(machine) }
        case .stopping:
            Text(L10n.tr("state.stopping"))
            Button(L10n.tr("action.forceStop")) { model.confirmForceStop(machine) }
        }
    }
}
