// SPDX-License-Identifier: MIT
import SwiftUI
import UmbralCore

/// Ayuda integrada. El texto se carga de `Ayuda.md` (o `Help.md`) en los
/// recursos de la aplicación y se muestra por secciones navegables: cada
/// título es un encabezado para VoiceOver (VO-Comando-H).
@MainActor
struct HelpView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var sections: [HelpSection] = []
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.tr("help.title"))
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($focused)
                .padding(20)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(sections) { s in
                        Text(s.title)
                            .font(s.level == 1 ? .title2.bold() : .headline)
                            .accessibilityAddTraits(.isHeader)
                            .padding(.top, 8)
                        ForEach(Array(s.paragraphs.enumerated()), id: \.offset) { _, p in
                            Text(p).textSelection(.enabled)
                        }
                    }
                }
                .padding(.horizontal, 20)
            }
            Divider()
            HStack {
                Spacer()
                Button(L10n.tr("common.close")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(16)
        }
        .frame(width: 680, height: 620)
        .onAppear {
            sections = HelpSection.load()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 300_000_000)
                focused = true
            }
        }
    }
}

struct HelpSection: Identifiable {
    let id = UUID()
    var title: String
    var level: Int
    var paragraphs: [String]

    static func load() -> [HelpSection] {
        let name = L10n.interfaceLanguage == "en" ? "Help" : "Ayuda"
        guard let url = Bundle.main.url(forResource: name, withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return [HelpSection(title: L10n.tr("help.missing"), level: 1, paragraphs: [])]
        }
        return parse(text)
    }

    /// Markdown muy sencillo: "#", "##" y "###" como títulos; el resto,
    /// párrafos separados por líneas en blanco. Las listas se leen como
    /// párrafos independientes.
    static func parse(_ text: String) -> [HelpSection] {
        var result: [HelpSection] = []
        var current = HelpSection(title: "", level: 1, paragraphs: [])
        var paragraph = ""
        func flushParagraph() {
            let p = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
            if !p.isEmpty { current.paragraphs.append(p) }
            paragraph = ""
        }
        for line in text.components(separatedBy: .newlines) {
            if line.hasPrefix("#") {
                flushParagraph()
                if !current.title.isEmpty || !current.paragraphs.isEmpty { result.append(current) }
                let level = line.prefix(while: { $0 == "#" }).count
                let title = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                current = HelpSection(title: title, level: level, paragraphs: [])
            } else if line.trimmingCharacters(in: .whitespaces).isEmpty {
                flushParagraph()
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.first?.isNumber == true && line.contains(". ") {
                flushParagraph()
                paragraph = line.hasPrefix("- ") || line.hasPrefix("* ") ? String(line.dropFirst(2)) : line
                flushParagraph()
            } else {
                paragraph += (paragraph.isEmpty ? "" : " ") + line.trimmingCharacters(in: .whitespaces)
            }
        }
        flushParagraph()
        if !current.title.isEmpty || !current.paragraphs.isEmpty { result.append(current) }
        return result.map { s in
            var s = s
            s.paragraphs = s.paragraphs.map { $0.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "") }
            return s
        }
    }
}
