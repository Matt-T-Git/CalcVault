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

    let kind: Kind

    @Environment(\.dismiss) private var dismiss
    @Environment(\.calcTheme) private var theme
    @State private var bodyText = AttributedString()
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
                        Text(bodyText)
                            .foregroundStyle(theme.primaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(20)
                            .textSelection(.enabled)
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

    private func load() {
        guard let url = Bundle.main.url(forResource: kind.resourceName, withExtension: "md"),
              let markdown = try? String(contentsOf: url, encoding: .utf8),
              let attributed = try? AttributedString(
                markdown: markdown,
                options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .full)
              ) else {
            failed = true
            return
        }
        bodyText = attributed
    }
}
