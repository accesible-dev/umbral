// SPDX-License-Identifier: MIT
import SwiftUI
import UmbralCore

/// Abrir una aplicación de Windows desde el Mac: lista del menú Inicio con
/// búsqueda. Intro abre la aplicación seleccionada.
@MainActor
struct WindowsAppsView: View {
    @ObservedObject var machine: MachineController
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selection: String?
    @FocusState private var searchFocused: Bool

    private var filtered: [WindowsApp] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return machine.windowsApps }
        return machine.windowsApps.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    private var selected: WindowsApp? { filtered.first { $0.id == selection } ?? (filtered.count == 1 ? filtered.first : nil) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.tr("apps.title")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(L10n.tr("apps.help")).font(.callout).foregroundStyle(.secondary)
            TextField(L10n.tr("apps.search"), text: $search)
                .focused($searchFocused)
                .onSubmit { launchSelected() }
                .accessibilityHint(L10n.tr("apps.search.hint"))
                .onChange(of: search) { _ in
                    let n = filtered.count
                    if !search.isEmpty { Announcer.shared.say(L10n.tr("apps.matches %ld", n)) }
                }
            if machine.loadingApps && machine.windowsApps.isEmpty {
                Text(L10n.tr("apps.loading"))
            }
            List(selection: $selection) {
                ForEach(filtered) { app in
                    Text(app.name).tag(app.id)
                }
            }
            .accessibilityLabel(L10n.tr("apps.list %ld", filtered.count))
            .frame(minHeight: 260)
            HStack {
                Button(L10n.tr("apps.refresh")) { machine.requestWindowsApps() }
                Spacer()
                Button(L10n.tr("common.close")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L10n.tr("apps.open")) { launchSelected() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selected == nil)
            }
        }
        .padding(20)
        .frame(minWidth: 460, minHeight: 440)
        .onAppear {
            searchFocused = true
            if machine.windowsApps.isEmpty { machine.requestWindowsApps() }
        }
    }

    private func launchSelected() {
        guard let app = selected else {
            Announcer.shared.say(L10n.tr("apps.noneSelected"), kind: .warning); return
        }
        machine.launchWindowsApp(app)
        dismiss()
    }
}
