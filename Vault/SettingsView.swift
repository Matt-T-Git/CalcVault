import SwiftUI
import LocalAuthentication

struct SettingsView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var biometricsEnabled = false
    @State private var biometricAvailable = false
    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var showChangePassword = false
    @State private var showWipeConfirm = false
    @State private var message: String?
    @State private var isBusy = false
    @State private var photoSlideshowSeconds: Double = 5
    @State private var videoPlaybackRate: Float = 1

    var body: some View {
        NavigationStack {
            List {
                Section("Security") {
                    if biometricAvailable {
                        Toggle("Face ID", isOn: $biometricsEnabled)
                            .tint(CalcTheme.vaultAccent)
                            .onChange(of: biometricsEnabled) { _, newValue in
                                Task { await toggleBiometrics(newValue) }
                            }
                    }

                    Button("Change Code") {
                        showChangePassword = true
                    }
                }

                Section {
                    Picker("Photo duration", selection: $photoSlideshowSeconds) {
                        ForEach([2.0, 3.0, 5.0, 8.0, 10.0], id: \.self) { seconds in
                            Text("\(Int(seconds)) seconds")
                                .tag(seconds)
                        }
                    }
                    .onChange(of: photoSlideshowSeconds) { _, _ in
                        saveSlideshowSettings()
                    }

                    Picker("Video speed", selection: $videoPlaybackRate) {
                        ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { rate in
                            Text(rate.formatted(.number.precision(.fractionLength(0...2))) + "×")
                                .tag(rate)
                        }
                    }
                    .onChange(of: videoPlaybackRate) { _, _ in
                        saveSlideshowSettings()
                    }
                } header: {
                    Text("Slideshows")
                } footer: {
                    Text("Photo duration controls how long each image remains visible. Video speed changes playback rate.")
                }

                Section("Danger Zone") {
                    Button("Erase Memory", role: .destructive) {
                        showWipeConfirm = true
                    }
                }

                if let message {
                    Section {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(CalcTheme.vaultSecondary)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(CalcTheme.vaultBackground)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .toolbarColorScheme(.dark, for: .navigationBar)
            .sheet(isPresented: $showChangePassword) {
                changePasswordSheet
            }
            .overlay {
                if showWipeConfirm {
                    ConfirmDialog(
                        title: "Erase all memory?",
                        confirmTitle: "Erase",
                        message: {
                            VStack(spacing: 14) {
                                Text("This permanently deletes all encrypted items and resets the calculator.")
                                Text("This cannot be undone.")
                                    .fontWeight(.bold)
                                    .foregroundStyle(.red)
                            }
                        },
                        onCancel: { showWipeConfirm = false },
                        onConfirm: {
                            showWipeConfirm = false
                            Task { await wipe() }
                        }
                    )
                    .transition(.themedDialog)
                }
            }
            .animation(CalcTheme.spring, value: showWipeConfirm)
            .onAppear {
                biometricsEnabled = session.biometricsEnabled
                let config = VaultConfig.load()
                photoSlideshowSeconds = config.photoSlideshowSeconds
                videoPlaybackRate = config.videoPlaybackRate
                let context = LAContext()
                var error: NSError?
                biometricAvailable = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
            }
        }
    }

    private var changePasswordSheet: some View {
        NavigationStack {
            Form {
                SecureField("Current code", text: $currentPassword)
                SecureField("New code", text: $newPassword)
                SecureField("Confirm new code", text: $confirmPassword)
            }
            .navigationTitle("Change Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showChangePassword = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await changePassword() }
                    }
                    .disabled(newPassword.count < 8 || newPassword != confirmPassword || isBusy)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func toggleBiometrics(_ enabled: Bool) async {
        do {
            try await VaultCryptoSession.shared.setBiometricsEnabled(enabled)
            session.refreshConfig()
            message = enabled ? "Face ID enabled." : "Face ID disabled."
        } catch {
            biometricsEnabled = session.biometricsEnabled
            message = error.localizedDescription
            Haptics.error()
        }
    }

    private func saveSlideshowSettings() {
        do {
            var config = VaultConfig.load()
            config.photoSlideshowSeconds = photoSlideshowSeconds
            config.videoPlaybackRate = videoPlaybackRate
            try config.save()
        } catch {
            message = "Could not save slideshow settings: \(error.localizedDescription)"
        }
    }

    private func changePassword() async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await VaultCryptoSession.shared.changePassword(current: currentPassword, newPassword: newPassword)
            currentPassword = ""
            newPassword = ""
            confirmPassword = ""
            showChangePassword = false
            message = "Code updated."
            Haptics.success()
        } catch {
            message = error.localizedDescription
            Haptics.error()
        }
    }

    private func wipe() async {
        do {
            try await VaultCryptoSession.shared.wipeVault()
            session.refreshConfig()
            session.lockNow()
            dismiss()
            Haptics.warning()
        } catch {
            message = error.localizedDescription
        }
    }
}
