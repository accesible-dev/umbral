// SPDX-License-Identifier: MIT
import SwiftUI
import UniformTypeIdentifiers
import UmbralCore

/// Asistente de creación: cuatro pasos y luego el progreso.
/// Todo se maneja con el teclado: Intro avanza, Escape cancela,
/// Comando-[ vuelve atrás. Al cambiar de paso, VoiceOver se sitúa en el
/// título del paso.
@MainActor
struct NewMachineWizard: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    enum Step: Int, CaseIterable { case source, account, resources, summary, progress }

    @State private var step: Step = .source
    @State private var useDownload = true
    @State private var language = WindowsLanguage.recommended()
    @State private var isoURL: URL?
    @State private var name = "Windows 11"
    @State private var userName = NSUserName().filter { $0.isLetter || $0.isNumber }.prefix(20).description
    @State private var password = ""
    @State private var passwordConfirm = ""
    @State private var computerName = "UMBRAL-PC"
    @State private var screenReader: GuestScreenReader = .narrator
    @State private var edition: WindowsEdition = .pro
    @State private var useRecommended = true
    @State private var cpu = 4
    @State private var memoryGB = 8
    @State private var diskGB = 64
    @State private var errors: [String] = []
    @StateObject private var coordinator = InstallCoordinator()
    @AccessibilityFocusState private var headingFocused: Bool

    private let host = HostResources.current()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($headingFocused)
                .padding([.top, .horizontal], 20)
            Text(L10n.tr("wizard.stepOf %ld %ld", step.rawValue + 1, Step.allCases.count))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)

            Group {
                switch step {
                case .source: sourceStep
                case .account: accountStep
                case .resources: resourcesStep
                case .summary: summaryStep
                case .progress: progressStep
                }
            }
            .padding(.top, 8)

            if !errors.isEmpty {
                VStack(alignment: .leading) {
                    ForEach(errors, id: \.self) { Text($0).foregroundStyle(.red) }
                }
                .padding(.horizontal, 20)
                .accessibilityElement(children: .combine)
            }

            Divider()
            buttons.padding(16)
        }
        .frame(width: 620, height: 560)
        .onDisappear {
            password = ""
            passwordConfirm = ""
        }
        .onAppear {
            applyRecommendation()
            focusHeading(after: 300)
        }
        .onChange(of: step) { _ in
            errors = []
            focusHeading(after: 200)
        }
    }

    /// Lleva el cursor de VoiceOver al título del paso.
    private func focusHeading(after milliseconds: UInt64) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: milliseconds * 1_000_000)
            headingFocused = true
        }
    }

    private var title: String {
        switch step {
        case .source: return L10n.tr("wizard.source.title")
        case .account: return L10n.tr("wizard.account.title")
        case .resources: return L10n.tr("wizard.resources.title")
        case .summary: return L10n.tr("wizard.summary.title")
        case .progress: return L10n.tr("wizard.progress.title")
        }
    }

    // MARK: Pasos

    private var sourceStep: some View {
        Form {
            Picker(L10n.tr("wizard.source.picker"), selection: $useDownload) {
                Text(L10n.tr("wizard.source.download")).tag(true)
                Text(L10n.tr("wizard.source.local")).tag(false)
            }
            .pickerStyle(.radioGroup)

            if useDownload {
                Picker(L10n.tr("wizard.source.language"), selection: $language) {
                    ForEach(WindowsLanguage.all) { Text($0.localizedName).tag($0) }
                }
                Text(L10n.tr("wizard.source.download.help"))
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                HStack {
                    Text(isoURL?.lastPathComponent ?? L10n.tr("wizard.source.noFile"))
                        .accessibilityLabel(L10n.tr("wizard.source.selected %@", isoURL?.lastPathComponent ?? L10n.tr("wizard.source.noFile")))
                    Spacer()
                    Button(L10n.tr("wizard.source.choose")) { chooseISO() }
                }
                Link(L10n.tr("wizard.source.openMicrosoft"),
                     destination: URL(string: "https://www.microsoft.com/software-download/windows11arm64")!)
                Text(L10n.tr("wizard.source.local.help"))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var accountStep: some View {
        Form {
            TextField(L10n.tr("wizard.account.machineName"), text: $name)
            TextField(L10n.tr("wizard.account.userName"), text: $userName)
                .accessibilityHint(L10n.tr("wizard.account.userName.hint"))
            SecureField(L10n.tr("wizard.account.password"), text: $password)
                .accessibilityHint(L10n.tr("wizard.account.password.hint"))
            SecureField(L10n.tr("wizard.account.passwordConfirm"), text: $passwordConfirm)
            TextField(L10n.tr("wizard.account.computerName"), text: $computerName)
                .accessibilityHint(L10n.tr("wizard.account.computerName.hint"))
            Picker(L10n.tr("wizard.account.screenReader"), selection: $screenReader) {
                ForEach(GuestScreenReader.allCases, id: \.self) { Text($0.localizedName).tag($0) }
            }
            .pickerStyle(.radioGroup)
            Picker(L10n.tr("wizard.account.edition"), selection: $edition) {
                ForEach(WindowsEdition.allCases, id: \.self) { Text($0.localizedName).tag($0) }
            }
            Text(L10n.tr("wizard.account.license"))
                .font(.callout).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    private var resourcesStep: some View {
        Form {
            Picker(L10n.tr("wizard.resources.mode"), selection: $useRecommended) {
                Text(L10n.tr("wizard.resources.recommended")).tag(true)
                Text(L10n.tr("wizard.resources.custom")).tag(false)
            }
            .pickerStyle(.radioGroup)
            .onChange(of: useRecommended) { rec in if rec { applyRecommendation() } }

            Stepper(value: $cpu, in: ConfigurationValidator.minCPU...max(ConfigurationValidator.minCPU, host.cpuCount - 1)) {
                Text(L10n.tr("wizard.resources.cpu %ld", cpu))
            }
            .disabled(useRecommended)
            .accessibilityValue(L10n.tr("wizard.resources.cpu %ld", cpu))

            Stepper(value: $memoryGB, in: 4...max(4, host.memoryMB / 1024 - 4), step: 2) {
                Text(L10n.tr("wizard.resources.memory %ld", memoryGB))
            }
            .disabled(useRecommended)
            .accessibilityValue(L10n.tr("wizard.resources.memory %ld", memoryGB))

            Stepper(value: $diskGB, in: ConfigurationValidator.minDiskGB...ConfigurationValidator.maxDiskGB, step: 8) {
                Text(L10n.tr("wizard.resources.disk %ld", diskGB))
            }
            .disabled(useRecommended)
            .accessibilityValue(L10n.tr("wizard.resources.disk %ld", diskGB))

            Text(L10n.tr("wizard.resources.host %ld %ld %ld", host.cpuCount, host.memoryMB / 1024, host.freeDiskGB))
                .font(.callout).foregroundStyle(.secondary)
            Text(L10n.tr("wizard.resources.dynamic"))
                .font(.callout).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    private var summaryStep: some View {
        Form {
            LabeledContent(L10n.tr("wizard.summary.source"),
                           value: useDownload ? L10n.tr("wizard.summary.download %@", language.localizedName) : (isoURL?.lastPathComponent ?? "-"))
            LabeledContent(L10n.tr("wizard.account.machineName"), value: name)
            LabeledContent(L10n.tr("wizard.account.userName"), value: userName)
            LabeledContent(L10n.tr("wizard.account.screenReader"), value: screenReader.localizedName)
            LabeledContent(L10n.tr("wizard.account.edition"), value: edition.localizedName)
            LabeledContent(L10n.tr("wizard.summary.resources"),
                           value: L10n.tr("vm.resourceSummary %ld %ld %ld", cpu, memoryGB, diskGB))
            Text(L10n.tr("wizard.summary.what"))
                .font(.callout).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    private var progressStep: some View {
        Form {
            ForEach(coordinator.steps) { s in
                HStack {
                    Image(systemName: icon(for: s.state)).accessibilityHidden(true)
                    VStack(alignment: .leading) {
                        Text(s.title)
                        if !s.detail.isEmpty { Text(s.detail).font(.callout).foregroundStyle(.secondary) }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(s.title), \(stateName(s.state))\(s.detail.isEmpty ? "" : ", " + s.detail)")
            }
            if coordinator.fraction > 0 && coordinator.fraction < 1 {
                ProgressView(value: coordinator.fraction)
                    .accessibilityLabel(L10n.tr("wizard.progress.download"))
                    .accessibilityValue(L10n.tr("progress.percent %ld", Int(coordinator.fraction * 100)))
            }
            if let failure = coordinator.failure {
                Text(failure).foregroundStyle(.red)
                if coordinator.canOpenMicrosoftPage {
                    Link(L10n.tr("wizard.source.openMicrosoft"),
                         destination: URL(string: "https://www.microsoft.com/software-download/windows11arm64")!)
                    Text(L10n.tr("wizard.progress.manualHelp")).font(.callout)
                }
            }
            if coordinator.finished {
                Text(L10n.tr("wizard.progress.done")).font(.headline)
            }
        }
        .formStyle(.grouped)
    }

    private func icon(for state: InstallCoordinator.StepState) -> String {
        switch state {
        case .pending: return "circle"
        case .running: return "arrow.triangle.2.circlepath"
        case .done: return "checkmark.circle.fill"
        case .failed: return "xmark.octagon.fill"
        case .skipped: return "minus.circle"
        }
    }

    private func stateName(_ state: InstallCoordinator.StepState) -> String {
        switch state {
        case .pending: return L10n.tr("step.pending")
        case .running: return L10n.tr("step.running")
        case .done: return L10n.tr("step.done")
        case .failed: return L10n.tr("step.failed")
        case .skipped: return L10n.tr("step.skipped")
        }
    }

    // MARK: Botones

    @ViewBuilder
    private var buttons: some View {
        HStack {
            if step == .progress {
                if coordinator.finished || coordinator.failure != nil {
                    if coordinator.failure != nil {
                        Button(L10n.tr("wizard.back")) { step = .summary }
                    }
                    Spacer()
                    Button(L10n.tr("common.close")) { dismiss() }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Spacer()
                    Button(L10n.tr("common.cancel")) { coordinator.cancel() }
                        .keyboardShortcut(.cancelAction)
                }
            } else {
                Button(L10n.tr("common.cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if step != .source {
                    Button(L10n.tr("wizard.back")) { back() }
                        .keyboardShortcut("[", modifiers: [.command])
                }
                Button(step == .summary ? L10n.tr("wizard.create") : L10n.tr("wizard.next")) { next() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func back() {
        if let prev = Step(rawValue: step.rawValue - 1) { step = prev }
    }

    private func next() {
        errors = validate(step)
        if !errors.isEmpty {
            Announcer.shared.say(errors.joined(separator: ". "), kind: .error)
            return
        }
        if step == .summary {
            step = .progress
            startInstall()
        } else if let n = Step(rawValue: step.rawValue + 1) {
            step = n
        }
    }

    private func validate(_ s: Step) -> [String] {
        switch s {
        case .source:
            if !useDownload && isoURL == nil { return [L10n.tr("validation.chooseISO")] }
            return []
        case .account:
            var e: [String] = []
            if name.trimmingCharacters(in: .whitespaces).isEmpty { e.append(ConfigurationValidator.Issue.nameEmpty.message) }
            if !ConfigurationValidator.isValidWindowsUserName(userName) { e.append(ConfigurationValidator.Issue.userNameInvalid.message) }
            if !ConfigurationValidator.isValidComputerName(computerName) { e.append(ConfigurationValidator.Issue.computerNameInvalid.message) }
            if password != passwordConfirm { e.append(L10n.tr("validation.passwordMismatch")) }
            if password.isEmpty { e.append(L10n.tr("validation.passwordEmpty")) }
            return e
        case .resources:
            return ConfigurationValidator.validate(makeConfig(), host: host).map(\.message)
        default:
            return []
        }
    }

    private func applyRecommendation() {
        let r = ResourceAdvisor.recommend(for: host)
        cpu = r.cpuCount
        memoryGB = r.memoryMB / 1024
        diskGB = r.diskGB
    }

    private func chooseISO() {
        let panel = NSOpenPanel()
        panel.title = L10n.tr("wizard.source.choose")
        panel.allowedContentTypes = [UTType(filenameExtension: "iso") ?? .diskImage]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            isoURL = url
            Announcer.shared.say(L10n.tr("wizard.source.selected %@", url.lastPathComponent))
        }
    }

    private func makeConfig() -> VMConfiguration {
        var c = VMConfiguration(name: name.trimmingCharacters(in: .whitespaces),
                                cpuCount: cpu, memoryMB: memoryGB * 1024, diskGB: diskGB)
        c.windowsLanguage = language.tag
        c.keyboardLayout = language.tag
        c.edition = edition
        c.screenReader = screenReader
        c.windowsUserName = userName
        c.computerName = computerName
        return c
    }

    private func startInstall() {
        let config = makeConfig()
        let account = WindowsAccount(userName: userName, password: password, computerName: computerName)
        let source: InstallCoordinator.Source = useDownload ? .download(language) : .localISO(isoURL!)
        // La contraseña se conserva solo mientras el asistente está abierto,
        // para poder reintentar si algo falla; se borra al cerrarlo.
        Task { await coordinator.run(config: config, account: account, source: source, model: model) }
    }
}
