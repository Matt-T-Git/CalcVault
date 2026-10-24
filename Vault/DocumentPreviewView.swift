import SwiftUI
import UniformTypeIdentifiers
import QuickLook

/// Tracks unsaved document edits so the viewer can confirm before closing.
@MainActor
@Observable
final class DocumentEditGate {
    var hasUnsavedChanges = false
}

struct DocumentPreviewView: View {
    let item: VaultItem
    let isActive: Bool
    let store: VaultStore
    var onSaved: (() async -> Void)? = nil

    @Environment(\.calcTheme) private var theme
    @Environment(DocumentEditGate.self) private var documentEdits
    @State private var text: String?
    @State private var draft = ""
    @State private var isSaving = false
    @State private var previewURL: URL?
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var showQuickLookWarning = false
    @State private var didOfferQuickLook = false
    @State private var scrollToken: DocumentScrollToken?

    private let maximumTextBytes: Int64 = 5 * 1024 * 1024

    private enum Kind: Equatable {
        case pdf
        case text
        case quickLook
    }

    private var kind: Kind {
        guard let type = UTType(item.uti) else { return .quickLook }
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .text) || type.conforms(to: .sourceCode) { return .text }
        return .quickLook
    }

    var body: some View {
        ZStack {
            Color.black

            if text != nil {
                ProtectedTextView(text: draft, scrollToken: scrollToken, isEditable: true) { updated in
                    draft = updated
                    documentEdits.hasUnsavedChanges = isActive && updated != text
                }
                .accessibilityLabel("Text document, \(item.displayName)")
                .accessibilityHint(documentEdits.hasUnsavedChanges ? "Edited. Save to keep the changes." : "Editable text.")
            } else if let previewURL {
                switch kind {
                case .pdf:
                    ProtectedPDFView(url: previewURL, scrollToken: scrollToken)
                        .accessibilityLabel("PDF document, \(item.displayName)")
                case .quickLook:
                    QuickLookPreview(url: previewURL)
                        .accessibilityLabel("Document preview, \(item.displayName)")
                case .text:
                    EmptyView()
                }
            } else if let errorText {
                ContentUnavailableView(
                    "Preview Unavailable",
                    systemImage: "doc.questionmark",
                    description: Text(errorText)
                )
                .foregroundStyle(.white)
                .accessibilityLabel("Preview unavailable for \(item.displayName). \(errorText)")
            } else if isLoading {
                ProgressView()
                    .tint(.white)
                    .accessibilityLabel("Loading \(item.displayName)")
            } else if kind == .quickLook {
                VStack(spacing: 16) {
                    Image(systemName: "doc.fill")
                        .font(.largeTitle.weight(.light))
                        .foregroundStyle(theme.vaultAccent)
                    Text(item.displayName)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Button("Preview File") {
                        showQuickLookWarning = true
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.vaultAccent)
                }
                .padding(32)
            }

            if showQuickLookWarning {
                ConfirmDialog(
                    title: "Open Quick Look?",
                    confirmTitle: "Preview",
                    isDestructive: false,
                    message: {
                        VStack(spacing: 14) {
                            Text("Quick Look requires a temporary decrypted copy of this file.")
                            Text("It will be deleted when you close the preview or lock Calc.")
                            Text("Still screenshots of Quick Look previews cannot be reliably hidden.")
                                .fontWeight(.bold)
                                .foregroundStyle(.white)
                        }
                    },
                    onCancel: { showQuickLookWarning = false },
                    onConfirm: {
                        showQuickLookWarning = false
                        Task { await prepareQuickLook() }
                    }
                )
                .transition(.themedDialog)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if canJumpDocument {
                DocumentJumpButtons { edge in
                    jump(to: edge)
                }
            }
        }
        .overlay(alignment: .bottom) {
            if text != nil, draft != text {
                Button(isSaving ? "Saving" : "Save") {
                    Task { await saveText() }
                }
                .disabled(isSaving)
                .font(.body.weight(.semibold))
                .padding(.horizontal, 22)
                .frame(minHeight: 44)
                .background(.ultraThinMaterial, in: Capsule())
                .foregroundStyle(.white)
                .padding(.bottom, 24)
                .accessibilityIdentifier("document.save")
            }
        }
        .onChange(of: isActive) { _, active in
            documentEdits.hasUnsavedChanges = active && draft != (text ?? "")
        }
        .task(id: isActive) {
            guard isActive else {
                if draft == (text ?? "") {
                    cleanUp()
                } else {
                    documentEdits.hasUnsavedChanges = true
                }
                return
            }
            await prepareIfNeeded()
        }
        .onDisappear(perform: cleanUp)
    }

    @MainActor
    private func prepareIfNeeded() async {
        guard previewURL == nil, text == nil, errorText == nil else { return }
        switch kind {
        case .pdf:
            isLoading = true
            defer { isLoading = false }
            do {
                previewURL = try await VaultTempExport.decryptToTempFile(item, store: store)
            } catch is CancellationError {
                return
            } catch {
                errorText = error.localizedDescription
            }

        case .text:
            guard item.byteSize <= maximumTextBytes else {
                errorText = SecurityError.textPreviewTooLarge.localizedDescription
                return
            }
            isLoading = true
            defer { isLoading = false }
            do {
                let data = try await store.decryptItemData(item)
                try Task.checkCancellation()
                guard let decoded = decodeText(data) else {
                    throw SecurityError.previewUnavailable
                }
                text = decoded
                draft = decoded
                documentEdits.hasUnsavedChanges = false
            } catch is CancellationError {
                return
            } catch {
                errorText = error.localizedDescription
            }

        case .quickLook:
            if !didOfferQuickLook {
                didOfferQuickLook = true
                showQuickLookWarning = true
            }
        }
    }

    @MainActor
    private func prepareQuickLook() async {
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        do {
            let url = try await VaultTempExport.decryptToTempFile(item, store: store)
            guard QLPreviewController.canPreview(url as NSURL) else {
                VaultTempExport.removeTempFile(url)
                throw SecurityError.previewUnavailable
            }
            previewURL = url
        } catch is CancellationError {
            return
        } catch {
            errorText = error.localizedDescription
        }
    }

    private var canJumpDocument: Bool {
        if text != nil { return true }
        return previewURL != nil && kind == .pdf
    }

    private func jump(to edge: VerticalEdge) {
        scrollToken = DocumentScrollToken(id: UUID(), edge: edge)
        let announcement = edge == .top
            ? String(localized: "Top of document")
            : String(localized: "Bottom of document")
        AccessibilityNotification.Announcement(announcement).post()
    }

    private func decodeText(_ data: Data) -> String? {
        for encoding in [String.Encoding.utf8, .utf16, .utf16LittleEndian, .utf16BigEndian, .isoLatin1] {
            if let value = String(data: data, encoding: encoding) {
                return value
            }
        }
        return nil
    }

    private func saveText() async {
        guard let text, draft != text else { return }
        isSaving = true
        defer { isSaving = false }
        let data = Data(draft.utf8)
        let url: URL
        do {
            url = try await VaultTemporaryFiles.shared.makeURL(filename: item.displayName)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            _ = try await store.replaceItemFile(from: url, for: item)
            await VaultTemporaryFiles.shared.remove(url)
        } catch {
            errorText = error.localizedDescription
            Haptics.error()
            return
        }
        self.text = draft
        documentEdits.hasUnsavedChanges = false
        Haptics.success()
        CalcAccessibility.announce(String(localized: "Document saved."))
        await onSaved?()
    }

    private func cleanUp() {
        VaultTempExport.removeTempFile(previewURL)
        previewURL = nil
        text = nil
        draft = ""
        documentEdits.hasUnsavedChanges = false
        errorText = nil
        scrollToken = nil
        showQuickLookWarning = false
        didOfferQuickLook = false
    }
}

/// Trailing controls that move a long text file or PDF to either edge.
private struct DocumentJumpButtons: View {
    let onJump: (VerticalEdge) -> Void

    @ScaledMetric(relativeTo: .body) private var diameter = 44.0

    var body: some View {
        VStack(spacing: 12) {
            Button {
                onJump(.top)
            } label: {
                Image(systemName: "arrow.up.to.line")
                    .font(.body.weight(.semibold))
                    .frame(width: max(diameter, 44), height: max(diameter, 44))
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Go to top")
            .accessibilityIdentifier("document.jumpToTop")

            Button {
                onJump(.bottom)
            } label: {
                Image(systemName: "arrow.down.to.line")
                    .font(.body.weight(.semibold))
                    .frame(width: max(diameter, 44), height: max(diameter, 44))
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Go to bottom")
            .accessibilityIdentifier("document.jumpToBottom")
        }
        .padding(.trailing, 16)
        .padding(.bottom, bottomClearance)
        .foregroundStyle(.white)
    }

    /// The document page is edge to edge, so this lifts the controls clear of the home indicator.
    private var bottomClearance: CGFloat {
        let inset = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .safeAreaInsets.bottom ?? 0
        return inset + 12
    }
}
