import SwiftUI

/// Pastes one direct image or video link and saves the file into Memory.
struct LinkImportSheet: View {
    let onSave: (RemoteFileDownloader.File) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.calcTheme) private var theme
    @State private var address = ""
    @State private var progress: Double?
    @State private var isDownloading = false
    @State private var errorText: String?
    @State private var downloadTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Link", text: $address)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .accessibilityIdentifier("link.address")
                } footer: {
                    Text("Paste a direct link to a photo or video. Web pages are not saved.")
                }

                if isDownloading {
                    Section {
                        if let progress {
                            ProgressView(value: progress) {
                                Text("Downloading")
                            }
                            .accessibilityValue("\(Int(progress * 100)) percent")
                        } else {
                            ProgressView("Downloading")
                        }
                        Button("Cancel", role: .cancel) {
                            downloadTask?.cancel()
                        }
                    }
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .foregroundStyle(theme.vaultSecondary)
                    }
                }
            }
            .navigationTitle("Add from Link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        downloadTask?.cancel()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { startDownload() }
                        .disabled(isDownloading || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .interactiveDismissDisabled(isDownloading)
    }

    private func startDownload() {
        errorText = nil
        isDownloading = true
        progress = nil
        let link = address
        downloadTask = Task {
            do {
                let file = try await RemoteFileDownloader.download(link, policy: .imageOrVideo) { value in
                    Task { @MainActor in
                        progress = value
                    }
                }
                try Task.checkCancellation()
                try await onSave(file)
                Haptics.success()
                dismiss()
            } catch is CancellationError {
                isDownloading = false
                progress = nil
            } catch {
                errorText = error.localizedDescription
                isDownloading = false
                progress = nil
                Haptics.error()
            }
        }
    }
}
