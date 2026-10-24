import SwiftUI
import MapKit
import PDFKit
import UniformTypeIdentifiers

struct ImageInfoView: View {
    let item: VaultItem
    let store: VaultStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.calcTheme) private var theme
    @State private var sections: [ImageMetadataSection] = []
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var showEditor = false

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView()
                        .tint(theme.vaultAccent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel("Loading details for \(item.displayName)")
                } else if let errorText {
                    ContentUnavailableView(
                        "No Details",
                        systemImage: "info.circle",
                        description: Text(errorText)
                    )
                    .accessibilityLabel("Unable to load details for \(item.displayName). \(errorText)")
                } else {
                    List {
                        Section {
                            LabeledContent("Name", value: item.displayName)
                            LabeledContent("Type", value: localizedType)
                            LabeledContent("Size", value: ByteCountFormatter.string(
                                fromByteCount: item.byteSize,
                                countStyle: .file
                            ))
                            LabeledContent("Stored", value: item.createdAt.formatted(date: .abbreviated, time: .shortened))
                            LabeledContent("Favourite", value: item.isFavorite ? "Yes" : "No")
                            LabeledContent("Hidden from All", value: item.isHiddenFromLibrary ? "Yes" : "No")
                            LabeledContent("Folder", value: item.folderID == nil ? "Unfiled" : "Filed")
                        }

                        ForEach(sections) { section in
                            Section(section.title) {
                                if section.title == String(localized: "Location"),
                                   let coordinate = locationCoordinate(in: section) {
                                    locationMap(coordinate)
                                }
                                ForEach(section.fields) { field in
                                    LabeledContent(field.label, value: field.value)
                                }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(theme.vaultBackground)
            .navigationTitle("Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                if canEditDetails {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Edit Details") { showEditor = true }
                    }
                }
            }
        }
        .task { await load() }
        .sheet(isPresented: $showEditor) {
            MetadataEditView(item: item, store: store) {
                await load()
            }
        }
    }

    private func locationCoordinate(in section: ImageMetadataSection) -> CLLocationCoordinate2D? {
        for field in section.fields {
            guard let pair = MediaMetadataDraft.coordinatePair(from: field.value) else { continue }
            return CLLocationCoordinate2D(latitude: pair.latitude, longitude: pair.longitude)
        }
        return nil
    }

    private func locationMap(_ coordinate: CLLocationCoordinate2D) -> some View {
        let position = MapCameraPosition.region(
            MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
            )
        )
        return Map(initialPosition: position) {
            Marker("Location", coordinate: coordinate)
        }
        .frame(height: 200)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Location map")
        .accessibilityValue(String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude))
        .id("\(coordinate.latitude),\(coordinate.longitude)")
    }

    private var canEditDetails: Bool {
        switch item.mediaType {
        case .image, .video, .audio: true
        case .file, .password: false
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            switch item.mediaType {
            case .image:
                let data = try await store.decryptItemData(item)
                sections = ImageMetadataReader.sections(from: data)
            case .video, .audio:
                let url = try await VaultTempExport.decryptToTempFile(item, store: store)
                defer { VaultTempExport.removeTempFile(url) }
                sections = await VideoMetadataReader.sections(
                    from: url,
                    byteCount: item.byteSize,
                    title: item.mediaType == .audio
                        ? String(localized: "Audio")
                        : String(localized: "Video")
                )
            case .file, .password:
                sections = try await documentSections()
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    private var localizedType: String {
        UTType(item.uti)?.localizedDescription
            ?? {
                switch item.mediaType {
                case .image: "Image"
                case .video: "Video"
                case .audio: "Audio"
                case .file: "File"
                case .password: "Password"
                }
            }()
    }

    private func documentSections() async throws -> [ImageMetadataSection] {
        guard let type = UTType(item.uti) else { return [] }
        if type.conforms(to: .pdf) {
            let url = try await VaultTempExport.decryptToTempFile(item, store: store)
            defer { VaultTempExport.removeTempFile(url) }
            guard let document = PDFDocument(url: url) else { return [] }
            var fields = [
                ImageMetadataField(label: "Pages", value: "\(document.pageCount)")
            ]
            if let attributes = document.documentAttributes {
                if let title = attributes[PDFDocumentAttribute.titleAttribute] as? String, !title.isEmpty {
                    fields.append(.init(label: "Title", value: title))
                }
                if let author = attributes[PDFDocumentAttribute.authorAttribute] as? String, !author.isEmpty {
                    fields.append(.init(label: "Author", value: author))
                }
            }
            return [ImageMetadataSection(title: "Document", fields: fields)]
        }

        if type.conforms(to: .text), item.byteSize <= 5 * 1024 * 1024 {
            let data = try await store.decryptItemData(item)
            guard let text = String(data: data, encoding: .utf8) else { return [] }
            return [
                ImageMetadataSection(
                    title: "Text",
                    fields: [
                        .init(label: "Lines", value: "\(text.components(separatedBy: .newlines).count)"),
                        .init(label: "Characters", value: "\(text.count)")
                    ]
                )
            ]
        }
        return []
    }
}
