import SwiftUI

struct LegalDocumentView: View {
    enum Kind: String, Identifiable {
        case privacy
        case terms

        var id: String { rawValue }

        var title: String {
            switch self {
            case .privacy: "Privacy Policy"
            case .terms: "Terms of Use"
            }
        }

        var resourceName: String {
            switch self {
            case .privacy: "PrivacyPolicy"
            case .terms: "TermsOfUse"
            }
        }
    }

    private struct Block: Identifiable {
        enum Style {
            case date
            case heading
            case body
            case bullet
        }

        let id: Int
        let style: Style
        let text: String
    }

    let kind: Kind

    @Environment(\.dismiss) private var dismiss
    @Environment(\.calcTheme) private var theme
    @State private var blocks: [Block] = []
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Group {
                if failed {
                    ContentUnavailableView(
                        "Couldn’t Open This Page",
                        systemImage: "doc.text",
                        description: Text("The \(kind.title) isn’t available right now.")
                    )
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(blocks) { block in
                                blockView(block)
                            }
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .background(theme.vaultBackground)
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { load() }
    }

    @ViewBuilder
    private func blockView(_ block: Block) -> some View {
        switch block.style {
        case .date:
            Text(block.text)
                .font(.subheadline)
                .foregroundStyle(theme.vaultSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .heading:
            Text(block.text)
                .font(.title3.bold())
                .foregroundStyle(theme.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 12)
                .accessibilityAddTraits(.isHeader)
        case .body:
            paragraph(block.text)
        case .bullet:
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("•")
                    .font(.body)
                    .foregroundStyle(theme.vaultSecondary)
                    .accessibilityHidden(true)
                paragraph(block.text)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func paragraph(_ text: String) -> some View {
        Text(.init(text))
            .font(.body)
            .foregroundStyle(theme.primaryText)
            .tint(theme.vaultAccent)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func load() {
        guard let url = Bundle.main.url(forResource: kind.resourceName, withExtension: "md"),
              let markdown = try? String(contentsOf: url, encoding: .utf8) else {
            failed = true
            return
        }
        let parsed = Self.blocks(in: markdown)
        if parsed.isEmpty {
            failed = true
            return
        }
        blocks = parsed
    }

    private static func blocks(in markdown: String) -> [Block] {
        var blocks: [Block] = []
        var paragraphLines: [String] = []

        func flushParagraph() {
            let text = paragraphLines.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            paragraphLines.removeAll()
            guard !text.isEmpty else { return }
            let style: Block.Style = text.hasPrefix("Last updated") ? .date : .body
            blocks.append(Block(id: blocks.count, style: style, text: text))
        }

        for rawLine in markdown.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flushParagraph()
                continue
            }
            if line.hasPrefix("# ") {
                flushParagraph()
                continue
            }
            if line.hasPrefix("## ") {
                flushParagraph()
                let title = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                blocks.append(Block(id: blocks.count, style: .heading, text: title))
                continue
            }
            if line.hasPrefix("- ") {
                flushParagraph()
                let item = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                blocks.append(Block(id: blocks.count, style: .bullet, text: item))
                continue
            }
            paragraphLines.append(line)
        }
        flushParagraph()
        return blocks
    }
}
