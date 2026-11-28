// SPDX-License-Identifier: MIT
import SwiftUI
import UmbralCore

@MainActor
struct SnapshotsView: View {
    @ObservedObject var machine: MachineController
    @Environment(\.dismiss) private var dismiss
    @State private var snapshots: [Snapshot] = []
    @State private var selection: String?
    @State private var newName = ""
    @State private var working = false
    @State private var confirmRestore: Snapshot?
    @State private var confirmDelete: Snapshot?
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.tr("snapshots.title %@", machine.name))
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(L10n.tr("snapshots.help")).font(.callout).foregroundStyle(.secondary)
            if machine.isActive {
                Text(L10n.tr("snapshots.mustStop")).foregroundStyle(.orange)
            }

            List(selection: $selection) {
                ForEach(snapshots) { s in
                    VStack(alignment: .leading) {
                        Text(s.name)
                        if let date = s.date {
                            Text(date.formatted(date: .abbreviated, time: .shortened))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .tag(s.tag)
                    .accessibilityElement(children: .combine)
                }
            }
            .accessibilityLabel(L10n.tr("snapshots.list"))
            .frame(minHeight: 180)

            HStack {
                TextField(L10n.tr("snapshots.newName"), text: $newName)
                Button(L10n.tr("snapshots.create")) { Task { await create() } }
                    .disabled(machine.isActive || working || newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            HStack {
                Button(L10n.tr("snapshots.restore")) { confirmRestore = selected }
                    .disabled(selected == nil || machine.isActive || working)
                Button(L10n.tr("snapshots.delete"), role: .destructive) { confirmDelete = selected }
                    .disabled(selected == nil || machine.isActive || working)
                Spacer()
                if working { ProgressView().controlSize(.small).accessibilityLabel(L10n.tr("common.working")) }
                Button(L10n.tr("common.close")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            if let message { Text(message) }
        }
        .padding(20)
        .frame(width: 560, height: 480)
        .task { await reload() }
        .alert(item: $confirmRestore) { s in
            Alert(title: Text(L10n.tr("snapshots.confirmRestore %@", s.name)),
                  message: Text(L10n.tr("snapshots.confirmRestore.message")),
                  primaryButton: .destructive(Text(L10n.tr("snapshots.restore"))) { Task { await restore(s) } },
                  secondaryButton: .cancel(Text(L10n.tr("common.cancel"))))
        }
        .background(EmptyView().alert(item: $confirmDelete) { s in
            Alert(title: Text(L10n.tr("snapshots.confirmDelete %@", s.name)),
                  primaryButton: .destructive(Text(L10n.tr("snapshots.delete"))) { Task { await delete(s) } },
                  secondaryButton: .cancel(Text(L10n.tr("common.cancel"))))
        })
    }

    private var selected: Snapshot? { snapshots.first { $0.tag == selection } }

    private var manager: SnapshotManager? {
        guard let tools = try? QEMUTools.locate() else { return nil }
        return SnapshotManager(bundle: machine.bundle, tools: tools)
    }

    private func say(_ text: String, _ kind: Announcer.Kind = .info) {
        message = text
        Announcer.shared.say(text, kind: kind)
    }

    private func reload() async {
        guard let manager else { return }
        do { snapshots = try await manager.list() } catch { say(error.localizedDescription, .error) }
    }

    private func create() async {
        guard let manager else { return }
        working = true; defer { working = false }
        do {
            let s = try await manager.create(name: newName)
            newName = ""
            await reload()
            say(L10n.tr("snapshots.created %@", s.name), .success)
        } catch { say(error.localizedDescription, .error) }
    }

    private func restore(_ s: Snapshot) async {
        guard let manager else { return }
        working = true; defer { working = false }
        do {
            try await manager.restore(s)
            say(L10n.tr("snapshots.restored %@", s.name), .success)
        } catch { say(error.localizedDescription, .error) }
    }

    private func delete(_ s: Snapshot) async {
        guard let manager else { return }
        working = true; defer { working = false }
        do {
            try await manager.delete(s)
            await reload()
            say(L10n.tr("snapshots.deleted %@", s.name), .success)
        } catch { say(error.localizedDescription, .error) }
    }
}
