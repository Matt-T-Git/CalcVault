import SwiftUI
import UniformTypeIdentifiers

struct MetadataEditView: View {
    let item: VaultItem
    let store: VaultStore
    var onSaved: () async -> Void

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calcTheme) private var theme

    @State private var draft = MediaMetadataDraft(showsCameraFields: true, showsCreditFields: false)
    @State private var includeDate = false
    @State private var takenAt = Date()
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var didLoad = false
    @State private var latitudeText = ""
    @State private var longitudeText = ""
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView()
                        .tint(theme.vaultAccent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel("Loading details for \(item.displayName)")
                } else {
                    Form {
                        if draft.showsCreditFields {
                            creditSection
                        }
                        captureSection
                        if draft.showsCameraFields {
                            cameraSection
                        }
                        locationSection
                        descriptionSection

                        if let errorText {
                            Section {
                                Text(errorText)
                                    .foregroundStyle(.red)
                                    .accessibilityAddTraits(.isStaticText)
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(theme.vaultBackground)
            .navigationTitle("Edit Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: saveTapped)
                        .disabled(!didLoad || isSaving)
                        .fontWeight(.semibold)
                }
            }
        }
        .task { await load() }
        .protectFromScreenCapture(enabled: session.screenCaptureProtectionEnabled)
    }

    private var captureSection: some View {
        Section("Capture") {
            Toggle("Include date taken", isOn: $includeDate)
            if includeDate {
                DatePicker("Taken", selection: $takenAt, displayedComponents: [.date, .hourAndMinute])
            }
        }
    }

    private var cameraSection: some View {
        Section("Camera") {
            TextField("Make", text: $draft.make)
                .textInputAutocapitalization(.words)
            TextField("Model", text: $draft.model)
                .textInputAutocapitalization(.words)
            TextField("Software", text: $draft.software)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            TextField("Lens", text: $draft.lens)
                .textInputAutocapitalization(.words)
        }
    }

    private var creditSection: some View {
        Section("Credits") {
            TextField("Title", text: $draft.title)
            TextField("Artist", text: $draft.artist)
                .textInputAutocapitalization(.words)
        }
    }

    private var locationSection: some View {
        Section {
            Toggle("Include location", isOn: $draft.includeLocation)
            if draft.includeLocation {
                TextField("Latitude", text: $latitudeText)
                    .keyboardType(.numbersAndPunctuation)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Longitude", text: $longitudeText)
                    .keyboardType(.numbersAndPunctuation)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        } header: {
            Text("Location")
        } footer: {
            Text("Location is stored in the file. Turn this off before sharing if you don’t want it included.")
        }
    }

    private var descriptionSection: some View {
        Section("Description") {
            TextField("Description", text: $draft.userComment, axis: .vertical)
                .lineLimit(3...6)
        }
    }

    private func load() async {
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        do {
            switch item.mediaType {
            case .image:
                let data = try await store.decryptItemData(item)
                draft = MediaMetadataDraft.fromImageData(data)
            case .video, .audio:
                let url = try await VaultTempExport.decryptToTempFile(item, store: store)
                defer { VaultTempExport.removeTempFile(url) }
                draft = await VideoMetadataWriter.draft(from: url)
            case .file, .password:
                throw SecurityError.invalidMetadata(String(localized: "Details for this file type can’t be edited."))
            }
            includeDate = draft.takenAt != nil
            takenAt = draft.takenAt ?? Date()
            latitudeText = Self.coordinateText(draft.latitude)
            longitudeText = Self.coordinateText(draft.longitude)
            didLoad = true
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func saveTapped() {
        Task { await save() }
    }

    private func save() async {
        isSaving = true
        errorText = nil
        defer { isSaving = false }
        draft.takenAt = includeDate ? takenAt : nil
        if draft.includeLocation {
            draft.latitude = MediaMetadataDraft.parseCoordinate(latitudeText)
            draft.longitude = MediaMetadataDraft.parseCoordinate(longitudeText)
        }
        do {
            _ = try draft.validatedLocation()
            switch item.mediaType {
            case .image:
                try await saveImage()
            case .video, .audio:
                try await saveAudiovisual()
            case .file, .password:
                throw SecurityError.invalidMetadata(String(localized: "Details for this file type can’t be edited."))
            }
            Haptics.success()
            await onSaved()
            dismiss()
        } catch is CancellationError {
            return
        } catch {
            Haptics.error()
            errorText = error.localizedDescription
        }
    }

    private static func coordinateText(_ value: Double?) -> String {
        guard let value else { return "" }
        var text = String(format: "%.6f", value)
        while text.contains("."), text.hasSuffix("0") {
            text.removeLast()
        }
        if text.hasSuffix(".") {
            text.removeLast()
        }
        return text
    }

    private func saveImage() async throws {
        let data = try await store.decryptItemData(item)
        let updated = try await ImageMetadataWriter.applying(draft, to: data)
        let temp = try await VaultTemporaryFiles.shared.makeURL(filename: "\(item.id.uuidString).img")
        defer { Task { await VaultTemporaryFiles.shared.remove(temp) } }
        try updated.write(to: temp, options: [.atomic, .completeFileProtection])
        _ = try await store.replaceItemFile(from: temp, for: item)
    }

    private func saveAudiovisual() async throws {
        let input = try await VaultTempExport.decryptToTempFile(item, store: store)
        let output = try await VaultTemporaryFiles.shared.makeURL(filename: "edited-\(item.displayName)")
        defer {
            VaultTempExport.removeTempFile(input)
            Task { await VaultTemporaryFiles.shared.remove(output) }
        }
        let uti = UTType(item.uti) ?? (item.mediaType == .audio ? .mpeg4Audio : .quickTimeMovie)
        try await VideoMetadataWriter.applying(draft, from: input, to: output, uti: uti)
        _ = try await store.replaceItemFile(from: output, for: item)
    }
}
