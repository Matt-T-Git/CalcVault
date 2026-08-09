import SwiftUI
import LocalAuthentication

struct SettingsView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var biometricsEnabled = false
    @State private var biometricType: LABiometryType = .none
    @State private var biometricUnavailableReason: String?
    @State private var isTogglingBiometrics = false
    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var showChangePassword = false
    @State private var showWipeConfirm = false
    @State private var message: String?
    @State private var isBusy = false
    @State private var photoSlideshowSeconds: Double = 5
    @State private var videoPlaybackRate: Float = 1
    @State private var clipboardClearSeconds: Int = 60
    @State private var screenCaptureProtectionEnabled = true

    private var biometricLabel: String {
        switch biometricType {
        case .touchID: "Touch ID"
        case .faceID: "Face ID"
        case .opticID: "Optic ID"
        default: "Biometrics"
        }
    }

    private var biometricSymbol: String {
        switch biometricType {
        case .touchID: "touchid"
        case .opticID: "opticid"
        default: "faceid"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if biometricType != .none {
                        Toggle(isOn: Binding(
                            get: { biometricsEnabled },
                            set: { newValue in
                                guard newValue != biometricsEnabled, !isTogglingBiometrics else { return }
                                biometricsEnabled = newValue
                                Task { await toggleBiometrics(newValue) }
                            }
                        )) {
                            Label(biometricLabel, systemImage: biometricSymbol)
                        }
                        .tint(CalcTheme.vaultAccent)
                        .disabled(biometricUnavailableReason != nil && !biometricsEnabled)
                    }
                    
                    Toggle(isOn: Binding(
                        get: { screenCaptureProtectionEnabled },
                        set: { enabled in
                            screenCaptureProtectionEnabled = enabled
                            saveScreenCaptureSetting()
                        }
                    )) {
                        Label("Screen Capture Protection", systemImage: "eye.slash")
                    }
                    .tint(CalcTheme.vaultAccent)

                    Button("Change Code") {
                        showChangePassword = true
                    }
                } header: {
                    Text("Security")
                } footer: {
                    if let biometricUnavailableReason {
                        Text(biometricUnavailableReason)
                    } else if biometricType != .none {
                        Text("Unlock Memory with \(biometricLabel) by holding the calculator display. You can turn this off at any time.")
                    }
                    Text("When enabled, screenshots hide decrypted photos and videos, while screen recording and AirPlay hide all of Memory. App-switcher protection remains enabled separately.")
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

                Section {
                    Picker("Clear after", selection: $clipboardClearSeconds) {
                        ForEach(VaultConfig.clipboardTTLOptions, id: \.seconds) { option in
                            Text(option.label).tag(option.seconds)
                        }
                    }
                    .onChange(of: clipboardClearSeconds) { _, _ in
                        saveClipboardSettings()
                    }
                } header: {
                    Text("Clipboard")
                } footer: {
                    Text("Copied vault images are cleared from the pasteboard after this delay, and always when Memory locks.")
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
                clipboardClearSeconds = config.clipboardClearSeconds
                screenCaptureProtectionEnabled = config.screenCaptureProtectionEnabled
                refreshBiometricAvailability()
            }
        }
    }

    private func refreshBiometricAvailability() {
        let context = LAContext()
        var error: NSError?
        let canEvaluate = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        biometricType = context.biometryType

        if canEvaluate {
            biometricUnavailableReason = nil
        } else if biometricType != .none {
            // Hardware exists but isn't usable right now (not enrolled, locked out, etc.).
            biometricUnavailableReason = error?.localizedDescription
                ?? "\(biometricLabel) is not available. Check Settings → \(biometricLabel) & Passcode."
        } else {
            biometricUnavailableReason = nil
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
        isTogglingBiometrics = true
        defer { isTogglingBiometrics = false }
        do {
            try await VaultCryptoSession.shared.setBiometricsEnabled(enabled)
            session.refreshConfig()
            biometricsEnabled = enabled
            message = enabled ? "\(biometricLabel) enabled." : "\(biometricLabel) disabled."
            Haptics.success()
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

    private func saveClipboardSettings() {
        do {
            var config = VaultConfig.load()
            config.clipboardClearSeconds = clipboardClearSeconds
            try config.save()
            message = clipboardClearSeconds == 0
                ? "Clipboard auto-clear off. Copies still clear when Memory locks."
                : "Clipboard will clear after \(VaultConfig.clipboardTTLOptions.first { $0.seconds == clipboardClearSeconds }?.label.lowercased() ?? "\(clipboardClearSeconds)s")."
        } catch {
            message = "Could not save clipboard settings: \(error.localizedDescription)"
        }
    }

    private func saveScreenCaptureSetting() {
        do {
            var config = VaultConfig.load()
            config.screenCaptureProtectionEnabled = screenCaptureProtectionEnabled
            try config.save()
            session.refreshConfig()
            message = screenCaptureProtectionEnabled
                ? "Screen capture protection enabled."
                : "Screen capture protection disabled."
        } catch {
            screenCaptureProtectionEnabled = session.screenCaptureProtectionEnabled
            message = "Could not save screen capture protection: \(error.localizedDescription)"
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
