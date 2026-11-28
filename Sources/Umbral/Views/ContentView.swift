// SPDX-License-Identifier: MIT
import SwiftUI
import UmbralCore

@MainActor
struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            MachineListView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        } detail: {
            if let machine = model.selected {
                MachineDetailView(machine: machine)
                    .id(machine.id)
            } else {
                WelcomeView()
            }
        }
        .sheet(isPresented: $model.showingWizard) {
            NewMachineWizard()
                .environmentObject(model)
        }
        .sheet(item: $model.settingsFor) { machine in
            MachineSettingsView(machine: machine)
        }
        .sheet(item: $model.snapshotsFor) { machine in
            SnapshotsView(machine: machine)
        }
        .sheet(item: $model.usbFor) { machine in
            USBDevicesView(machine: machine)
        }
        .sheet(item: $model.appsFor) { machine in
            WindowsAppsView(machine: machine)
        }
        .sheet(isPresented: $model.showingHelp) {
            HelpView()
        }
        .alert(item: $model.pendingConfirmation) { c in
            Alert(title: Text(c.title), message: Text(c.message),
                  primaryButton: .destructive(Text(c.destructiveLabel), action: c.action),
                  secondaryButton: .cancel(Text(L10n.tr("common.cancel"))))
        }
    }
}

@MainActor
struct MachineListView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        List(selection: $model.selection) {
            Section(L10n.tr("list.header")) {
                ForEach(model.machines) { machine in
                    MachineRow(machine: machine)
                        .tag(machine.id)
                        .contextMenu {
                            Button(L10n.tr("action.settings")) { model.settingsFor = machine }
                            Button(L10n.tr("action.snapshots")) { model.snapshotsFor = machine }
                            Button(L10n.tr("menu.clone")) { model.clone(machine) }
                            Button(L10n.tr("menu.export")) { model.exportBackup(machine) }
                            Button(L10n.tr("menu.showInFinder")) { model.showInFinder(machine) }
                            Divider()
                            Button(L10n.tr("menu.delete"), role: .destructive) { model.confirmDelete(machine) }
                        }
                }
            }
        }
        .accessibilityLabel(L10n.tr("list.accessibility"))
        .toolbar {
            ToolbarItem {
                Button {
                    model.showingWizard = true
                } label: {
                    Label(L10n.tr("menu.new"), systemImage: "plus")
                }
                .help(L10n.tr("menu.new"))
            }
        }
    }
}

@MainActor
struct MachineRow: View {
    @ObservedObject var machine: MachineController

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(machine.name).font(.headline)
            Text(machine.runState.localizedName).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(machine.accessibilitySummary)
    }
}

@MainActor
struct WelcomeView: View {
    @EnvironmentObject var model: AppModel
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 18) {
            Text(L10n.tr("welcome.title"))
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($focused)
            Text(L10n.tr("welcome.body"))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)
            if let problem = model.qemuProblem {
                Text(problem)
                    .foregroundStyle(.red)
                    .frame(maxWidth: 520)
                    .accessibilityLabel(L10n.tr("welcome.qemuProblem %@", problem))
            }
            Button(L10n.tr("welcome.create")) { model.showingWizard = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            Button(L10n.tr("menu.import")) { model.importMachine() }
            Button(L10n.tr("menu.help")) { model.showingHelp = true }
        }
        .padding(40)
        .onAppear { focused = true }
    }
}
