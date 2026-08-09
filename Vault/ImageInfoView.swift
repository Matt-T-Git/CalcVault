import SwiftUI

struct ImageInfoView: View {
    let item: VaultItem

    @Environment(\.dismiss) private var dismiss
    @State private var sections: [ImageMetadataSection] = []
    @State private var isLoading = true
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView()
                        .tint(CalcTheme.vaultAccent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorText {
                    ContentUnavailableView(
                        "No Details",
                        systemImage: "info.circle",
                        description: Text(errorText)
                    )
                } else if sections.isEmpty {
                    ContentUnavailableView(
                        "No Metadata",
                        systemImage: item.mediaType == .video ? "video" : "photo",
                        description: Text(
                            item.mediaType == .video
                            ? "This video does not include readable camera or location metadata."
                            : "This image does not include camera or location metadata."
                        )
                    )
                } else {
                    List {
                        Section {
                            LabeledContent("Name", value: item.displayName)
                            LabeledContent(
                                "Type",
                                value: item.mediaType == .video ? "Video" : "Photo"
                            )
                            LabeledContent("Stored", value: item.createdAt.formatted(date: .abbreviated, time: .shortened))
                        }

                        ForEach(sections) { section in
                            Section(section.title) {
                                ForEach(section.fields) { field in
                                    LabeledContent(field.label, value: field.value)
                                }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(CalcTheme.vaultBackground)
            .navigationTitle("Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let data = try await VaultStore.shared.decryptItemData(item)
            switch item.mediaType {
            case .image:
                sections = ImageMetadataReader.sections(from: data)
            case .video:
                sections = await VideoMetadataReader.sections(from: data, uti: item.uti)
            case .file:
                sections = []
            }
        } catch {
            errorText = error.localizedDescription
        }
    }
}
