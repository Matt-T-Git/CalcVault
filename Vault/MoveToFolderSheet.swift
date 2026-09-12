import SwiftUI

/// Picks a destination folder for Move to… — roots with indented children, plus No Folder.
struct MoveToFolderSheet: View {
    let folders: [VaultFolder]
    let currentFolderID: UUID?
    var showsCurrentSelection = true
    var onSelect: (UUID?) -> Void
    /// Omitted when the sheet is used to relocate a deleted folder's contents, where creating a
    /// new folder mid-flow would be confusing.
    var onCreateFolder: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.calcTheme) private var theme

    private var roots: [VaultFolder] {
        folders.filter(\.isRoot).sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private func children(of root: VaultFolder) -> [VaultFolder] {
        folders.filter { $0.parentID == root.id }.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Button {
                    onSelect(nil)
                    dismiss()
                } label: {
                    HStack {
                        Label("No Folder", systemImage: "tray")
                        Spacer()
                        if showsCurrentSelection && currentFolderID == nil {
                            Image(systemName: "checkmark")
                                .foregroundStyle(theme.vaultAccent)
                        }
                    }
                }
                .accessibilityValue(
                    selectionValue(isSelected: currentFolderID == nil)
                )
                .accessibilityAddTraits(
                    showsCurrentSelection && currentFolderID == nil ? .isSelected : []
                )

                ForEach(roots) { root in
                    Button {
                        onSelect(root.id)
                        dismiss()
                    } label: {
                        HStack {
                            Label(root.name, systemImage: "folder")
                            Spacer()
                            if showsCurrentSelection && currentFolderID == root.id {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(theme.vaultAccent)
                            }
                        }
                    }
                    .accessibilityValue(
                        selectionValue(isSelected: currentFolderID == root.id)
                    )
                    .accessibilityAddTraits(
                        showsCurrentSelection && currentFolderID == root.id ? .isSelected : []
                    )

                    ForEach(children(of: root)) { child in
                        Button {
                            onSelect(child.id)
                            dismiss()
                        } label: {
                            HStack {
                                Label(child.name, systemImage: "folder")
                                    .padding(.leading, 20)
                                Spacer()
                                if showsCurrentSelection && currentFolderID == child.id {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(theme.vaultAccent)
                                }
                            }
                        }
                        .accessibilityValue(
                            selectionValue(isSelected: currentFolderID == child.id)
                        )
                        .accessibilityAddTraits(
                            showsCurrentSelection && currentFolderID == child.id ? .isSelected : []
                        )
                    }
                }

                if let onCreateFolder {
                    Section {
                        Button {
                            dismiss()
                            onCreateFolder()
                        } label: {
                            Label("New Folder", systemImage: "folder.badge.plus")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(theme.vaultBackground)
            .navigationTitle("Move to…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func selectionValue(isSelected: Bool) -> String {
        guard showsCurrentSelection else { return "" }
        return isSelected ? "Selected" : "Not selected"
    }
}
