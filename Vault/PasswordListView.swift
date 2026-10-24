import SwiftUI
import UniformTypeIdentifiers

/// Passwords stored in the open vault. They never appear in the media grid.
struct PasswordListView: View {
    let store: VaultStore

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calcTheme) private var theme
    @State private var entries: [LoadedPassword] = []
    @State private var query = ""
    @State private var editor: PasswordEditorRoute?
    @State private var pendingDelete: LoadedPassword?
    @State private var errorText: String?
    @State private var isLoading = true

    private struct LoadedPassword: Identifiable {
        let item: VaultItem
        var record: PasswordRecord
        var id: UUID { item.id }
    }

    private enum PasswordEditorRoute: Identifiable, Hashable {
        case create
        case edit(UUID)

        var id: String {
            switch self {
            case .create: "create"
            case .edit(let itemID): itemID.uuidString
            }
        }
    }

    private var filtered: [LoadedPassword] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return entries }
        return entries.filter { entry in
            entry.item.displayName.localizedCaseInsensitiveContains(trimmed)
                || entry.record.site.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("Loading passwords")
                } else if entries.isEmpty {
                    ContentUnavailableView(
                        "No Passwords",
                        systemImage: "key",
                        description: Text("Generated passwords stay in Memory.")
                    )
                } else if filtered.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    List {
                        ForEach(filtered) { entry in
                            Button {
                                editor = .edit(entry.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.item.displayName)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(theme.primaryText)
                                    if !entry.record.site.isEmpty {
                                        Text(entry.record.site)
                                            .font(.subheadline)
                                            .foregroundStyle(theme.vaultSecondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .accessibilityLabel(rowLabel(entry))
                            .swipeActions {
                                Button("Delete", role: .destructive) {
                                    pendingDelete = entry
                                }
                            }
                            .contextMenu {
                                Button("Copy Password") {
                                    copy(entry.record.password)
                                }
                                Button("Delete", role: .destructive) {
                                    pendingDelete = entry
                                }
                            }
                        }
                    }
                    .searchable(text: $query, prompt: "Name or site")
                }
            }
            .navigationTitle("Passwords")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("New Password", systemImage: "plus") {
                        editor = .create
                    }
                    .accessibilityLabel("New password")
                }
            }
            .navigationDestination(item: $editor) { route in
                PasswordEditorView(
                    existing: existingItem(for: route),
                    record: existingRecord(for: route),
                    onSave: { name, record, existing in
                        try await save(name: name, record: record, existing: existing)
                    }
                )
            }
            .overlay {
                if let pendingDelete {
                    ConfirmDialog(
                        title: "Delete password?",
                        confirmTitle: "Delete",
                        message: {
                            Text("\(pendingDelete.item.displayName) will be removed from Memory.")
                        },
                        onCancel: { self.pendingDelete = nil },
                        onConfirm: {
                            let entry = pendingDelete
                            self.pendingDelete = nil
                            Task { await delete(entry) }
                        }
                    )
                }
            }
            .alert("Couldn’t save", isPresented: errorBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorText ?? "")
            }
        }
        .task { await reload() }
        .protectFromScreenCapture(enabled: session.screenCaptureProtectionEnabled)
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { errorText != nil },
            set: { if !$0 { errorText = nil } }
        )
    }

    private func rowLabel(_ entry: LoadedPassword) -> String {
        if entry.record.site.isEmpty {
            return entry.item.displayName
        }
        return "\(entry.item.displayName), \(entry.record.site)"
    }

    private func existingItem(for route: PasswordEditorRoute) -> VaultItem? {
        guard case .edit(let id) = route else { return nil }
        return entries.first { $0.id == id }?.item
    }

    private func existingRecord(for route: PasswordEditorRoute) -> PasswordRecord {
        guard case .edit(let id) = route else { return PasswordRecord() }
        return entries.first { $0.id == id }?.record ?? PasswordRecord()
    }

    private func reload() async {
        isLoading = entries.isEmpty
        defer { isLoading = false }
        do {
            let items = try await store.listItems().filter { $0.mediaType == .password }
            var loaded: [LoadedPassword] = []
            for item in items {
                let data = try await store.decryptItemData(item)
                let record = try JSONDecoder().decode(PasswordRecord.self, from: data)
                loaded.append(LoadedPassword(item: item, record: record))
            }
            entries = loaded
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func save(name: String, record: PasswordRecord, existing: VaultItem?) async throws {
        let data = try JSONEncoder().encode(record)
        let url = try await VaultTemporaryFiles.shared.makeURL(filename: "password.json")
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            if let existing {
                _ = try await store.replaceItemFile(from: url, for: existing, displayName: name)
            } else {
                let type = UTType(importedAs: VaultPasswordFormat.utiIdentifier, conformingTo: .data)
                _ = try await store.importFile(
                    from: url,
                    displayName: name,
                    uti: type,
                    sourceLocalIdentifier: nil,
                    folderID: nil
                )
            }
            await VaultTemporaryFiles.shared.remove(url)
        } catch {
            await VaultTemporaryFiles.shared.remove(url)
            throw error
        }
        await reload()
    }

    private func delete(_ entry: LoadedPassword) async {
        do {
            try await store.deleteItem(entry.item.id)
            entries.removeAll { $0.id == entry.id }
            Haptics.success()
        } catch {
            errorText = error.localizedDescription
            Haptics.error()
        }
    }

    private func copy(_ secret: String) {
        let seconds = session.clipboardClearSeconds
        SecurePasteboard.copySecret(secret, clearAfter: seconds > 0 ? seconds : nil)
        Haptics.success()
        CalcAccessibility.announce(String(localized: "Password copied"))
    }
}

private struct PasswordEditorView: View {
    let existing: VaultItem?
    let onSave: (String, PasswordRecord, VaultItem?) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppSession.self) private var session
    @Environment(\.calcTheme) private var theme
    @State private var name: String
    @State private var username: String
    @State private var password: String
    @State private var site: String
    @State private var notes: String
    @State private var revealPassword = false
    @State private var options = PasswordGenerator.Options()
    @State private var isSaving = false
    @State private var errorText: String?

    init(
        existing: VaultItem?,
        record: PasswordRecord,
        onSave: @escaping (String, PasswordRecord, VaultItem?) async throws -> Void
    ) {
        self.existing = existing
        self.onSave = onSave
        _name = State(initialValue: existing?.displayName ?? "")
        _username = State(initialValue: record.username)
        _password = State(initialValue: record.password)
        _site = State(initialValue: record.site)
        _notes = State(initialValue: record.notes)
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name)
                TextField("Username", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                passwordField
                TextField("Site", text: $site)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                TextField("Notes", text: $notes, axis: .vertical)
                    .lineLimit(3...6)
            }

            Section {
                Stepper(value: $options.length, in: PasswordGenerator.minimumLength...PasswordGenerator.maximumLength) {
                    Text("Length \(options.length)")
                }
                .accessibilityIdentifier("password.length")
                Toggle("Uppercase", isOn: $options.includesUppercase)
                Toggle("Lowercase", isOn: $options.includesLowercase)
                Toggle("Numbers", isOn: $options.includesNumbers)
                Toggle("Symbols", isOn: $options.includesSymbols)
                Button("Generate") { generate() }
                    .disabled(!options.hasSelection)
            } header: {
                Text("Generator")
            } footer: {
                Text("Generate fills the password. It is not copied until you tap Copy.")
            }

            if !password.isEmpty {
                Section {
                    Button("Copy Password") { copy() }
                }
            }

            if let errorText {
                Section {
                    Text(errorText)
                        .foregroundStyle(theme.vaultSecondary)
                }
            }
        }
        .navigationTitle(existing == nil ? "New Password" : "Password")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { Task { await save() } }
                    .disabled(isSaving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .protectFromScreenCapture(enabled: session.screenCaptureProtectionEnabled)
    }

    @ViewBuilder
    private var passwordField: some View {
        HStack {
            if revealPassword {
                TextField("Password", text: $password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } else {
                SecureField("Password", text: $password)
            }
            Button(revealPassword ? "Hide" : "Show") {
                revealPassword.toggle()
            }
            .accessibilityLabel(revealPassword ? "Hide password" : "Show password")
        }
    }

    private func generate() {
        do {
            password = try PasswordGenerator.generate(options)
            Haptics.success()
        } catch {
            errorText = error.localizedDescription
            Haptics.error()
        }
    }

    private func copy() {
        let seconds = session.clipboardClearSeconds
        SecurePasteboard.copySecret(password, clearAfter: seconds > 0 ? seconds : nil)
        Haptics.success()
        CalcAccessibility.announce(String(localized: "Password copied"))
    }

    private func save() async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }
        let record = PasswordRecord(username: username, password: password, site: site, notes: notes)
        do {
            try await onSave(trimmed, record, existing)
            Haptics.success()
            dismiss()
        } catch {
            errorText = error.localizedDescription
            Haptics.error()
        }
    }
}
