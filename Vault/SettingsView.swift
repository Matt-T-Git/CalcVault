import SwiftUI
import UIKit
import LocalAuthentication

struct SettingsFormState {
    var biometryType: LABiometryType
    var biometricUnavailableReason: String?
    var biometricsEnabled: Bool
    var autoLockSeconds: Int
    var screenCaptureProtectionEnabled: Bool
    var pictureInPictureEnabled: Bool
    var autoPictureInPictureEnabled: Bool
    var airPlayEnabled: Bool
    var tiltHideEnabled: Bool
    var tiltHideStyle: TiltHideStyle
    var panicModeEnabled: Bool
    var panicTriggers: Set<PanicTrigger>
    var panicDestination: PanicDestination
    var scientificModeEnabled: Bool
    var omitCaptureDetails: Bool
    var photoSlideshowTransition: PhotoSlideshowTransition
    var decoyModeEnabled: Bool
    var photoSlideshowSeconds: Double
    var videoPlaybackRate: Float
    var clipboardClearSeconds: Int

    @MainActor
    init(session: AppSession) {
        biometryType = session.biometryType
        biometricUnavailableReason = session.biometricUnavailableReason
        biometricsEnabled = session.biometricsEnabled
        autoLockSeconds = session.autoLockSeconds
        screenCaptureProtectionEnabled = session.screenCaptureProtectionEnabled
        pictureInPictureEnabled = session.pictureInPictureEnabled
        autoPictureInPictureEnabled = session.autoPictureInPictureEnabled
        airPlayEnabled = session.airPlayEnabled
        tiltHideEnabled = session.tiltHideEnabled
        tiltHideStyle = session.tiltHideStyle
        panicModeEnabled = session.panicModeEnabled
        panicTriggers = session.panicTriggers
        panicDestination = session.panicDestination
        scientificModeEnabled = session.scientificModeEnabled
        omitCaptureDetails = session.omitCaptureDetails
        photoSlideshowTransition = session.photoSlideshowTransition
        decoyModeEnabled = session.decoyModeEnabled
        photoSlideshowSeconds = session.photoSlideshowSeconds
        videoPlaybackRate = session.videoPlaybackRate
        clipboardClearSeconds = session.clipboardClearSeconds
    }
}

struct SettingsView: View {
    @Environment(AppSession.self) private var session
    @Environment(AppearancePreferences.self) private var appearancePreferences
    @Environment(\.calcTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var biometricsEnabled = false
    private let biometryType: LABiometryType
    private let biometricUnavailableReason: String?
    @State private var isTogglingBiometrics = false
    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var showChangePassword = false
    @State private var showWipeConfirm = false
    @State private var showTransfer = false
    @State private var message: String?
    @State private var isBusy = false
    @State private var autoLockSeconds = 30
    @State private var photoSlideshowSeconds: Double
    @State private var videoPlaybackRate: Float
    @State private var clipboardClearSeconds: Int
    @State private var screenCaptureProtectionEnabled: Bool
    @State private var pictureInPictureEnabled: Bool
    @State private var autoPictureInPictureEnabled: Bool
    @State private var airPlayEnabled: Bool
    @State private var tiltHideEnabled: Bool
    @State private var tiltHideStyle: TiltHideStyle
    @State private var panicModeEnabled: Bool
    @State private var panicTriggers: Set<PanicTrigger>
    @State private var panicDestination: PanicDestination
    @State private var scientificModeEnabled: Bool
    @State private var omitCaptureDetails: Bool
    @State private var photoSlideshowTransition: PhotoSlideshowTransition
    @State private var decoyModeEnabled: Bool
    @State private var memoryBytes: Int64 = 0
    @State private var availableBytes: Int64?
    @State private var showDecoySetup = false
    @State private var showDecoyWipeConfirm = false
    @State private var showVaultTour = false
    @State private var showCalculatorCoach = false
    @State private var legalDocument: LegalDocumentView.Kind?

    init(form: SettingsFormState) {
        biometryType = form.biometryType
        biometricUnavailableReason = form.biometricUnavailableReason
        _biometricsEnabled = State(initialValue: form.biometricsEnabled)
        _autoLockSeconds = State(initialValue: form.autoLockSeconds)
        _photoSlideshowSeconds = State(initialValue: form.photoSlideshowSeconds)
        _videoPlaybackRate = State(initialValue: form.videoPlaybackRate)
        _clipboardClearSeconds = State(initialValue: form.clipboardClearSeconds)
        _screenCaptureProtectionEnabled = State(initialValue: form.screenCaptureProtectionEnabled)
        _pictureInPictureEnabled = State(initialValue: form.pictureInPictureEnabled)
        _autoPictureInPictureEnabled = State(initialValue: form.autoPictureInPictureEnabled)
        _airPlayEnabled = State(initialValue: form.airPlayEnabled)
        _tiltHideEnabled = State(initialValue: form.tiltHideEnabled)
        _tiltHideStyle = State(initialValue: form.tiltHideStyle)
        _panicModeEnabled = State(initialValue: form.panicModeEnabled)
        _panicTriggers = State(initialValue: form.panicTriggers)
        _panicDestination = State(initialValue: form.panicDestination)
        _scientificModeEnabled = State(initialValue: form.scientificModeEnabled)
        _omitCaptureDetails = State(initialValue: form.omitCaptureDetails)
        _photoSlideshowTransition = State(initialValue: form.photoSlideshowTransition)
        _decoyModeEnabled = State(initialValue: form.decoyModeEnabled)
    }

    private var biometricLabel: String {
        switch biometryType {
        case .touchID: "Touch ID"
        case .faceID: "Face ID"
        case .opticID: "Optic ID"
        default: "Biometrics"
        }
    }

    private var appDisplayName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? "Calc"
    }

    private var appVersionLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
    }

    private var biometricSymbol: String {
        switch biometryType {
        case .touchID: "touchid"
        case .opticID: "opticid"
        default: "faceid"
        }
    }

    var body: some View {
        @Bindable var appearancePreferences = appearancePreferences
        NavigationStack {
            List {
                Section {
                    if biometryType != .none, session.activeVaultKind == .primary {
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
                        .tint(theme.vaultAccent)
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
                    .tint(theme.vaultAccent)
                    .accessibilityIdentifier("settings.screenCaptureProtection")

                    NavigationLink {
                        TiltHideSettingsView(
                            isEnabled: $tiltHideEnabled,
                            style: $tiltHideStyle,
                            onChange: saveTiltHideSettings
                        )
                    } label: {
                        HStack {
                            Label("Tilt to Hide", systemImage: "iphone.gen3.motion")
                            Spacer()
                            Text(tiltHideEnabled ? tiltHideStyle.title : "Off")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("settings.tiltHide")

                    Button("Change Code") {
                        showChangePassword = true
                    }
                    .accessibilityIdentifier("settings.changeCode")

                    Picker("Auto-lock", selection: $autoLockSeconds) {
                        Text("Immediately").tag(0)
                        Text("30 seconds").tag(30)
                        Text("1 minute").tag(60)
                        Text("5 minutes").tag(300)
                        Text("15 minutes").tag(900)
                    }
                    .settingsPickerChrome(theme)
                    .accessibilityIdentifier("settings.autoLock")
                    .onChange(of: autoLockSeconds) { _, seconds in
                        saveAutoLock(seconds)
                    }
                } header: {
                    Text("Security")
                } footer: {
                    if let biometricUnavailableReason {
                        Text(biometricUnavailableReason)
                    } else if biometryType != .none {
                        Text("Unlock Memory with \(biometricLabel) by holding the calculator display, or use the calculator's Unlock with biometrics accessibility action. You can turn this off at any time.")
                    }
                    Text("When enabled, screenshots hide decrypted photos and videos, and screen recording or AirPlay hides all of Memory. The app-switcher cover stays on either way.")
                    Text("This reduces casual capture. It can’t stop someone filming your screen, and protection may change with iOS updates. Lock Memory when you’re done.")
                }
                .listRowBackground(theme.vaultCard)

                Section {
                    Toggle(isOn: Binding(
                        get: { pictureInPictureEnabled },
                        set: { enabled in
                            pictureInPictureEnabled = enabled
                            if !enabled {
                                autoPictureInPictureEnabled = false
                            }
                            saveVideoPlayerSettings()
                        }
                    )) {
                        Label("Picture in Picture", systemImage: "pip")
                    }
                    .tint(theme.vaultAccent)
                    .accessibilityIdentifier("settings.pictureInPicture")

                    Toggle(isOn: Binding(
                        get: { autoPictureInPictureEnabled },
                        set: { enabled in
                            autoPictureInPictureEnabled = enabled
                            saveVideoPlayerSettings()
                        }
                    )) {
                        Label("Automatic Picture in Picture", systemImage: "pip.enter")
                    }
                    .tint(theme.vaultAccent)
                    .disabled(!pictureInPictureEnabled)
                    .accessibilityIdentifier("settings.autoPictureInPicture")

                    Toggle(isOn: Binding(
                        get: { airPlayEnabled },
                        set: { enabled in
                            airPlayEnabled = enabled
                            saveVideoPlayerSettings()
                        }
                    )) {
                        Label("AirPlay", systemImage: "airplay.video")
                    }
                    .tint(theme.vaultAccent)
                    .accessibilityIdentifier("settings.airPlay")
                } header: {
                    Text("Video Player")
                } footer: {
                    Text("All stay off until you turn them on. Picture in Picture plays the current video in a floating window from the button in the player. Automatic Picture in Picture also starts that window when you leave the app. AirPlay sends the video to another device. That video is no longer hidden from screenshots. Locking Memory stops it.")
                }
                .listRowBackground(theme.vaultCard)

                // Backup and transfer only ever act on the real vault's
                // settings, so they stay hidden while the decoy is open.
                if session.activeVaultKind == .primary {
                    Section {
                        NavigationLink {
                            BackupSettingsView()
                        } label: {
                            HStack {
                                Label("iCloud Backup", systemImage: "icloud")
                                Spacer()
                                Text(session.iCloudBackupEnabled ? "On" : "Off")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("settings.iCloudBackup")

                        Button {
                            showTransfer = true
                        } label: {
                            Label("Transfer to a New Device", systemImage: CurrentDevice.transferSymbolName)
                        }
                        .accessibilityIdentifier("settings.transfer")
                    } header: {
                        Text("Backup & Transfer")
                    } footer: {
                        Text("Both keep your files encrypted the whole way. Your code is never uploaded or sent.")
                    }
                    .listRowBackground(theme.vaultCard)
                }

                Section {
                    Toggle("Scientific Mode", isOn: $scientificModeEnabled)
                        .tint(theme.vaultAccent)
                        .onChange(of: scientificModeEnabled) { _, _ in
                            saveScientificMode()
                        }
                        .accessibilityIdentifier("settings.scientificMode")
                } header: {
                    Text("Calculator")
                } footer: {
                    Text("Adds advanced scientific functions to the calculator. It is off by default.")
                }
                .listRowBackground(theme.vaultCard)

                Section {
                    Picker("Appearance", selection: $appearancePreferences.appearance) {
                        ForEach(AppAppearance.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .settingsPickerChrome(theme)
                    .accessibilityIdentifier("settings.appearance")

                    VStack(alignment: .leading, spacing: 12) {
                        LabeledContent("App Color", value: appearancePreferences.accent.title)

                        HStack(spacing: 8) {
                            ForEach(AppAccent.allCases) { accent in
                                let isSelected = appearancePreferences.accent == accent
                                Button {
                                    appearancePreferences.accent = accent
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(accent.swatch)
                                            .frame(width: 36, height: 36)
                                        if isSelected {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundStyle(accent.foreground)
                                                .accessibilityHidden(true)
                                        }
                                    }
                                    .overlay {
                                        if isSelected {
                                            Circle()
                                                .stroke(theme.primaryText, lineWidth: 2)
                                                .padding(-4)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(accent.title)
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                                .accessibilityValue(isSelected ? "Selected" : "Not selected")
                                .accessibilityIdentifier("settings.accent.\(accent.rawValue)")
                            }
                        }
                    }
                    .accessibilityIdentifier("settings.accent")

                    VStack(alignment: .leading, spacing: 12) {
                        LabeledContent("App Icon", value: appearancePreferences.appIcon.title)

                        HStack(spacing: 8) {
                            ForEach(AppAccent.allCases) { icon in
                                let isSelected = appearancePreferences.appIcon == icon
                                Button {
                                    appearancePreferences.appIcon = icon
                                } label: {
                                    ThemedAppIconView(accent: icon)
                                        .frame(width: 36, height: 36)
                                        .overlay {
                                            if isSelected {
                                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                    .stroke(theme.primaryText, lineWidth: 2)
                                                    .padding(-4)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text("\(icon.title) icon"))
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                                .accessibilityValue(isSelected ? "Selected" : "Not selected")
                                .accessibilityIdentifier("settings.appIcon.\(icon.rawValue)")
                            }
                        }
                    }
                    .accessibilityIdentifier("settings.appIcon")
                } header: {
                    Text("Appearance")
                } footer: {
                    Text("Dark is the default. System follows the iPhone or iPad appearance.")
                    Text("App Color changes buttons, tints, and highlights. Backgrounds stay the same.")
                    Text("App Icon is the Home Screen icon. Orange is the default. The Home Screen can also show a dark or tinted version.")
                }
                .listRowBackground(theme.vaultCard)

                if session.activeVaultKind == .primary {
                    Section {
                        Toggle(isOn: Binding(
                            get: { decoyModeEnabled },
                            set: { enabled in
                                if enabled && !session.decoyConfigured {
                                    showDecoySetup = true
                                } else {
                                    saveDecoyMode(enabled)
                                }
                            }
                        )) {
                            Label("Enable Decoy Vault", systemImage: "rectangle.on.rectangle")
                        }
                        .tint(theme.vaultAccent)
                        .accessibilityIdentifier(CalcAccessibilityID.settingsDecoy)

                        if session.decoyConfigured {
                            Button {
                                showDecoySetup = true
                            } label: {
                                Label("Change Decoy Code", systemImage: "key")
                            }

                            Button("Erase All Decoy Vault Content", role: .destructive) {
                                showDecoyWipeConfirm = true
                            }
                        } else {
                            Text("Create a separate PIN and add harmless content to the decoy vault. It never shares files with the real vault.")
                                .font(.footnote)
                                .foregroundStyle(theme.vaultSecondary)
                        }
                    } header: {
                        Text("Decoy Vault")
                    } footer: {
                        Text("Optional duress mode. Set up and manage it only from the real vault. The decoy is disabled until you enable it.")
                    }
                    .listRowBackground(theme.vaultCard)
                }

                Section {
                    Toggle("Enable Panic Mode", isOn: $panicModeEnabled)
                        .tint(theme.vaultAccent)
                        .onChange(of: panicModeEnabled) { _, _ in
                            savePanicSettings()
                        }
                        .accessibilityIdentifier(CalcAccessibilityID.settingsPanic)

                    NavigationLink {
                        PanicTriggerSettingsView(selection: $panicTriggers) {
                            savePanicSettings()
                        }
                    } label: {
                        HStack {
                            Label("Triggers", systemImage: "bolt.shield")
                            Spacer()
                            Text(panicTriggerSummary)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(!panicModeEnabled)

                    Menu {
                        Picker("After panic", selection: $panicDestination) {
                            ForEach(PanicDestination.allCases) { destination in
                                HStack(spacing: 4) {
                                    Image(systemName: destination.systemImage)
                                    Text(destination.title)
                                }
                                .tag(destination)
                            }
                        }
                        .labelsHidden()
                    } label: {
                        HStack {
                            Text("After panic")
                                .foregroundStyle(theme.primaryText)
                            Spacer(minLength: 12)
                            HStack(spacing: 4) {
                                Image(systemName: panicDestination.systemImage)
                                    .accessibilityHidden(true)
                                Text(panicDestination.title)
                            }
                            .foregroundStyle(theme.vaultAccent)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .disabled(!panicModeEnabled)
                    .onChange(of: panicDestination) { _, _ in
                        savePanicSettings()
                    }

                    Button("Test Panic Mode") {
                        session.testPanicMode()
                    }
                    .disabled(!session.isUnlocked)
                } header: {
                    Text("Panic Mode")
                } footer: {
                    Text("Panic Mode works while Memory is open. It locks the vault and shows the calculator decoy. Testing locks the vault without opening another app.")
                }
                .listRowBackground(theme.vaultCard)

                Section {
                    Toggle("Omit capture details", isOn: $omitCaptureDetails)
                        .tint(theme.vaultAccent)
                        .onChange(of: omitCaptureDetails) { _, _ in
                            saveCaptureDetails()
                        }
                        .accessibilityIdentifier("settings.omitCaptureDetails")
                } header: {
                    Text("Camera")
                } footer: {
                    Text("Photos and videos taken in Calc are saved without location, camera, and date details.")
                }
                .listRowBackground(theme.vaultCard)

                Section {
                    Picker("Photo duration", selection: $photoSlideshowSeconds) {
                        ForEach([2.0, 3.0, 5.0, 8.0, 10.0], id: \.self) { seconds in
                            Text("\(Int(seconds)) seconds")
                                .tag(seconds)
                        }
                    }
                    .settingsPickerChrome(theme)
                    .onChange(of: photoSlideshowSeconds) { _, _ in
                        saveSlideshowSettings()
                    }
                    .accessibilityIdentifier(CalcAccessibilityID.settingsSlideshows)

                    Picker("Video speed", selection: $videoPlaybackRate) {
                        ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { rate in
                            Text(rate.formatted(.number.precision(.fractionLength(0...2))) + "×")
                                .tag(rate)
                        }
                    }
                    .settingsPickerChrome(theme)
                    .onChange(of: videoPlaybackRate) { _, _ in
                        saveSlideshowSettings()
                    }

                    Picker("Photo transition", selection: $photoSlideshowTransition) {
                        ForEach(PhotoSlideshowTransition.allCases) { transition in
                            Text(transition.title).tag(transition)
                        }
                    }
                    .settingsPickerChrome(theme)
                    .onChange(of: photoSlideshowTransition) { _, _ in
                        saveSlideshowSettings()
                    }
                    .accessibilityIdentifier("settings.photoTransition")
                } header: {
                    Text("Slideshows")
                } footer: {
                    Text("Photo duration controls how long each image remains visible. Photo transition is Cut, Fade, or Slow zoom. Video speed changes playback rate. Collage is chosen when a slideshow starts.")
                }
                .listRowBackground(theme.vaultCard)

                Section {
                    Picker("Clear after", selection: $clipboardClearSeconds) {
                        ForEach(VaultConfig.clipboardTTLOptions, id: \.seconds) { option in
                            Text(option.label).tag(option.seconds)
                        }
                    }
                    .settingsPickerChrome(theme)
                    .onChange(of: clipboardClearSeconds) { _, _ in
                        saveClipboardSettings()
                    }
                    .accessibilityIdentifier(CalcAccessibilityID.settingsClipboard)
                } header: {
                    Text("Clipboard")
                } footer: {
                    Text("Copied vault images are cleared from the pasteboard after this delay, and always when Memory locks.")
                }
                .listRowBackground(theme.vaultCard)

                Section {
                    LabeledContent("Memory", value: byteText(memoryBytes))
                    LabeledContent("Available", value: availableBytes.map(byteText) ?? String(localized: "Unavailable"))
                } header: {
                    Text("Storage")
                } footer: {
                    Text("Memory is the encrypted space used by this vault. Available is the free space left on this \(CurrentDevice.name).")
                }
                .listRowBackground(theme.vaultCard)
                .accessibilityIdentifier("settings.storage")

                Section {
                    Button {
                        showVaultTour = true
                    } label: {
                        Label("Vault tour", systemImage: "lightbulb")
                    }
                    .accessibilityIdentifier(CalcAccessibilityID.vaultTour)

                    Button {
                        showCalculatorCoach = true
                    } label: {
                        Label("How to open Memory", systemImage: "c.circle")
                    }
                    .accessibilityIdentifier(CalcAccessibilityID.calculatorShortcuts)
                } header: {
                    Text("Guides")
                } footer: {
                    Text("Replay the Vault tour, or how to hold AC and the display to open Memory.")
                }
                .listRowBackground(theme.vaultCard)

                Section {
                    LabeledContent("App Version", value: appVersionLabel)
                        .accessibilityIdentifier("settings.version")

                    Button {
                        if let url = URL(string: "mailto:help@dinkyapps.io") {
                            openURL(url)
                        }
                    } label: {
                        Label("Contact Support", systemImage: "envelope")
                    }
                    .accessibilityIdentifier("settings.contactSupport")

                    Button {
                        legalDocument = .privacy
                    } label: {
                        Label("Privacy Policy", systemImage: "hand.raised")
                    }
                    .accessibilityIdentifier("settings.privacyPolicy")

                    Button {
                        legalDocument = .terms
                    } label: {
                        Label("Terms of Use", systemImage: "doc.text")
                    }
                    .accessibilityIdentifier("settings.terms")
                } header: {
                    Text("About")
                }
                .listRowBackground(theme.vaultCard)

                Section("Danger Zone") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Erasing the \(activeVaultName.lowercased()) permanently deletes every encrypted photo, video, and file in the \(activeVaultName.lowercased()) vault.")
                            .foregroundStyle(theme.vaultSecondary)
                        Text("This action cannot be undone.")
                            .bold()
                            .underline()
                            .foregroundStyle(theme.vaultSecondary)
                    }
                    .font(.footnote)
                    .accessibilityElement(children: .combine)

                    Button("Erase All \(activeVaultName) Content", role: .destructive) {
                        showWipeConfirm = true
                    }
                }
                .listRowBackground(theme.vaultCard)

                if let message {
                    Section {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(theme.vaultSecondary)
                            .accessibilityAddTraits(.isStaticText)
                    }
                    .listRowBackground(theme.vaultCard)
                }

                Text("© 2026 Dinky Apps")
                    .font(.footnote)
                    .foregroundStyle(theme.vaultSecondary)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .accessibilityLabel("Copyright 2026 Dinky Apps")
            }
            .settingsListSurface(theme)
            .task { await loadStorage() }
            .accessibilityHidden(showWipeConfirm || showDecoyWipeConfirm)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showChangePassword) {
                changePasswordSheet
            }
            .fullScreenCover(isPresented: $showTransfer) {
                VaultTransferView(role: .sender) { showTransfer = false }
            }
            .fullScreenCover(isPresented: $showVaultTour) {
                VaultIntroView(mode: .guide) {
                    showVaultTour = false
                }
            }
            .fullScreenCover(isPresented: $showCalculatorCoach) {
                CalculatorCoachView(mode: .guide) {
                    showCalculatorCoach = false
                }
            }
            .sheet(item: $legalDocument) { kind in
                LegalDocumentView(kind: kind)
            }
            .sheet(isPresented: $showDecoySetup) {
                DecoyCodeSheet(isChange: session.decoyConfigured) { current, password in
                    if let current {
                        try await session.changeDecoyPassword(current: current, newPassword: password)
                    } else {
                        try await session.setupDecoy(password: password)
                    }
                    decoyModeEnabled = true
                }
            }
            .overlay {
                if showWipeConfirm {
                    ConfirmDialog(
                        title: "Erase \(activeVaultName)?",
                        confirmTitle: "Erase",
                        message: {
                            VStack(spacing: 14) {
                                Text("This permanently deletes all encrypted items in the \(activeVaultName.lowercased()).")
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
                } else if showDecoyWipeConfirm {
                    ConfirmDialog(
                        title: "Erase decoy vault?",
                        confirmTitle: "Erase Decoy",
                        message: {
                            VStack(spacing: 14) {
                                Text("This permanently deletes all content stored in the decoy vault.")
                                Text("The real vault is not affected.")
                                    .fontWeight(.bold)
                                    .foregroundStyle(theme.primaryText)
                            }
                        },
                        onCancel: { showDecoyWipeConfirm = false },
                        onConfirm: {
                            showDecoyWipeConfirm = false
                            Task { await wipeDecoy() }
                        }
                    )
                    .transition(.themedDialog)
                }
            }
            .animation(reduceMotion ? nil : CalcTheme.spring, value: showWipeConfirm)
            .onChange(of: message) { _, newMessage in
                if let newMessage {
                    CalcAccessibility.announce(newMessage)
                }
            }
            .onChange(of: appearancePreferences.appIcon) { _, icon in
                Task { await applyHomeScreenIcon(icon) }
            }
        }
        .dynamicTypeSize(.xSmall ... .xxxLarge)
        .preferredColorScheme(appearancePreferences.appearance.preferredColorScheme)
        .modifier(ForcedColorSchemeModifier(scheme: appearancePreferences.appearance.preferredColorScheme))
        .tint(theme.vaultAccent)
        .background {
            InterfaceStyleBridge(
                style: appearancePreferences.appearance.userInterfaceStyle,
                tint: UIColor(theme.vaultAccent)
            )
        }
        .id(appearancePreferences.appearance)
    }

    private var changePasswordSheet: some View {
        NavigationStack {
            Form {
                SecureField("Current code", text: $currentPassword)
                    .vaultCodeField()
                SecureField("New code", text: $newPassword)
                    .vaultCodeField()
                SecureField("Confirm new code", text: $confirmPassword)
                    .vaultCodeField()
                VaultCodeStrengthMeter(code: newPassword)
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
        .presentationDetents([.medium, .large])
    }

    private func toggleBiometrics(_ enabled: Bool) async {
        isTogglingBiometrics = true
        defer { isTogglingBiometrics = false }
        do {
            try await session.setActiveBiometricsEnabled(enabled)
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
            var config = VaultConfig.load(from: session.activePaths)
            config.photoSlideshowSeconds = photoSlideshowSeconds
            config.videoPlaybackRate = videoPlaybackRate
            config.photoSlideshowTransition = photoSlideshowTransition
            try config.save(to: session.activePaths)
            session.refreshConfig()
        } catch {
            message = String(localized: "Could not save slideshow settings: \(error.localizedDescription)")
        }
    }

    private func saveCaptureDetails() {
        do {
            var config = VaultConfig.load(from: session.activePaths)
            config.omitCaptureDetails = omitCaptureDetails
            try config.save(to: session.activePaths)
            session.refreshConfig()
        } catch {
            omitCaptureDetails = session.omitCaptureDetails
            message = String(localized: "Could not save camera settings: \(error.localizedDescription)")
            CalcAccessibility.announce(message ?? String(localized: "Could not save camera settings."))
        }
    }

    private func loadStorage() async {
        let items = (try? await session.activeStore.listItems()) ?? []
        memoryBytes = items.reduce(0) { $0 + $1.byteSize }
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        availableBytes = values?.volumeAvailableCapacityForImportantUsage
    }

    private func byteText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func saveClipboardSettings() {
        do {
            var config = VaultConfig.load(from: session.activePaths)
            config.clipboardClearSeconds = clipboardClearSeconds
            try config.save(to: session.activePaths)
            session.refreshConfig()
            message = clipboardClearSeconds == 0
                ? String(localized: "Clipboard auto-clear off. Copies still clear when Memory locks.")
                : String(localized: "Clipboard will clear after \(VaultConfig.clipboardTTLOptions.first { $0.seconds == clipboardClearSeconds }?.label.lowercased() ?? "\(clipboardClearSeconds)s").")
        } catch {
            message = String(localized: "Could not save clipboard settings: \(error.localizedDescription)")
        }
    }

    private func saveVideoPlayerSettings() {
        do {
            var config = VaultConfig.load(from: session.activePaths)
            config.pictureInPictureEnabled = pictureInPictureEnabled
            config.autoPictureInPictureEnabled = pictureInPictureEnabled && autoPictureInPictureEnabled
            config.airPlayEnabled = airPlayEnabled
            try config.save(to: session.activePaths)
            session.refreshConfig()
            autoPictureInPictureEnabled = session.autoPictureInPictureEnabled
        } catch {
            pictureInPictureEnabled = session.pictureInPictureEnabled
            autoPictureInPictureEnabled = session.autoPictureInPictureEnabled
            airPlayEnabled = session.airPlayEnabled
            message = String(localized: "Could not save video player settings: \(error.localizedDescription)")
        }
    }

    private func saveScreenCaptureSetting() {
        do {
            var config = VaultConfig.load(from: session.activePaths)
            config.screenCaptureProtectionEnabled = screenCaptureProtectionEnabled
            try config.save(to: session.activePaths)
            session.refreshConfig()
            message = screenCaptureProtectionEnabled
                ? String(localized: "Screen capture protection enabled.")
                : String(localized: "Screen capture protection disabled.")
        } catch {
            screenCaptureProtectionEnabled = session.screenCaptureProtectionEnabled
            message = String(localized: "Could not save screen capture protection: \(error.localizedDescription)")
        }
    }

    private func saveTiltHideSettings() {
        do {
            var config = VaultConfig.load(from: session.activePaths)
            config.tiltHideEnabled = tiltHideEnabled
            config.tiltHideStyle = tiltHideStyle
            try config.save(to: session.activePaths)
            session.refreshConfig()
        } catch {
            tiltHideEnabled = session.tiltHideEnabled
            tiltHideStyle = session.tiltHideStyle
            message = String(localized: "Could not save tilt to hide: \(error.localizedDescription)")
        }
    }

    private func savePanicSettings() {
        do {
            var config = VaultConfig.load(from: session.activePaths)
            config.panicModeEnabled = panicModeEnabled
            config.panicTriggers = panicTriggers
            config.panicDestination = panicDestination
            try config.save(to: session.activePaths)
            session.refreshConfig()
        } catch {
            message = String(localized: "Could not save panic settings: \(error.localizedDescription)")
        }
    }

    private func applyHomeScreenIcon(_ icon: AppAccent) async {
        do {
            try await AppIconSwitcher.apply(icon)
        } catch {
            appearancePreferences.appIcon = AppIconSwitcher.currentIcon
            message = String(localized: "Couldn’t change the Home Screen icon. Try again.")
            Haptics.error()
        }
    }

    private func saveScientificMode() {
        do {
            var config = VaultConfig.load(from: session.activePaths)
            config.scientificModeEnabled = scientificModeEnabled
            try config.save(to: session.activePaths)
            session.refreshConfig()
        } catch {
            scientificModeEnabled = session.scientificModeEnabled
            message = String(localized: "Could not save calculator settings: \(error.localizedDescription)")
            CalcAccessibility.announce(message ?? String(localized: "Could not save calculator settings."))
        }
    }

    private func saveAutoLock(_ seconds: Int) {
        do {
            try session.updateAutoLockSeconds(seconds)
        } catch {
            autoLockSeconds = session.autoLockSeconds
            message = String(localized: "Could not save auto-lock settings: \(error.localizedDescription)")
            CalcAccessibility.announce(message ?? String(localized: "Could not save auto-lock settings."))
        }
    }

    private func saveDecoyMode(_ enabled: Bool) {
        do {
            try session.setDecoyModeEnabled(enabled)
            decoyModeEnabled = enabled
            message = enabled ? "Decoy vault enabled." : "Decoy vault disabled."
        } catch {
            decoyModeEnabled = session.decoyModeEnabled
            message = error.localizedDescription
        }
    }

    private var panicTriggerSummary: String {
        if panicTriggers.count == PanicTrigger.allCases.count {
            return "All"
        }
        return "\(panicTriggers.count) selected"
    }

    private var activeVaultName: String {
        session.activeVaultKind == .primary ? "Real Vault" : "Decoy Vault"
    }

    private func changePassword() async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await session.changeActivePassword(current: currentPassword, newPassword: newPassword)
            currentPassword = ""
            newPassword = ""
            confirmPassword = ""
            showChangePassword = false
            message = String(localized: "Code updated.")
            Haptics.success()
        } catch {
            message = error.localizedDescription
            Haptics.error()
        }
    }

    private func wipe() async {
        do {
            try await session.wipeActiveVault()
            session.refreshConfig()
            await session.lockNow()
            dismiss()
            Haptics.warning()
        } catch {
            message = error.localizedDescription
        }
    }

    private func wipeDecoy() async {
        do {
            try await session.wipeDecoyVault()
            decoyModeEnabled = false
            message = String(localized: "Decoy vault erased.")
            Haptics.warning()
        } catch {
            message = error.localizedDescription
        }
    }
}

private extension View {
    func settingsListSurface(_ theme: CalcTheme) -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(theme.vaultBackground)
            .tint(theme.vaultAccent)
            .dynamicTypeSize(.xSmall ... .xxxLarge)
    }

    func settingsPickerChrome(_ theme: CalcTheme) -> some View {
        self
            .tint(theme.vaultAccent)
            .id(theme.accent)
    }
}

private struct TiltHideSettingsView: View {
    @Binding var isEnabled: Bool
    @Binding var style: TiltHideStyle
    let onChange: () -> Void
    @Environment(\.calcTheme) private var theme

    var body: some View {
        List {
            Section {
                Toggle("Tilt to Hide", isOn: $isEnabled)
                    .tint(theme.vaultAccent)
                    .onChange(of: isEnabled) { _, _ in
                        onChange()
                    }

                ForEach(TiltHideStyle.allCases) { option in
                    Button {
                        style = option
                        onChange()
                    } label: {
                        HStack(spacing: 12) {
                            TiltHideStylePreview(style: option)
                            Text(option.title)
                                .foregroundStyle(theme.primaryText)
                            Spacer(minLength: 8)
                            Image(systemName: style == option ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(style == option ? theme.vaultAccent : theme.vaultSecondary)
                                .accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!isEnabled)
                    .accessibilityAddTraits(style == option ? .isSelected : [])
                }
            } footer: {
                Text("Tilt the phone sideways and a cover sweeps in from the opposite edge. Tilt back to uncover.")
            }
            .listRowBackground(theme.vaultCard)
        }
        .settingsListSurface(theme)
        .navigationTitle("Tilt to Hide")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct TiltHideStylePreview: View {
    let style: TiltHideStyle

    var body: some View {
        Group {
            switch style {
            case .black:
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(.black)
            case .gradientBlur:
                mosaic
                    .blur(radius: 4)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .frame(width: 44, height: 44)
        .accessibilityHidden(true)
    }

    private var mosaic: some View {
        let rows: [[Color]] = [
            [Color(red: 0.55, green: 0.72, blue: 0.62), Color(red: 0.82, green: 0.62, blue: 0.42), Color(red: 0.45, green: 0.58, blue: 0.72)],
            [Color(red: 0.72, green: 0.48, blue: 0.55), Color(red: 0.62, green: 0.55, blue: 0.38), Color(red: 0.48, green: 0.66, blue: 0.58)],
            [Color(red: 0.42, green: 0.55, blue: 0.68), Color(red: 0.68, green: 0.58, blue: 0.72), Color(red: 0.58, green: 0.68, blue: 0.48)]
        ]
        return VStack(spacing: 2) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: 2) {
                    ForEach(rows[row].indices, id: \.self) { column in
                        rows[row][column]
                    }
                }
            }
        }
    }
}

private struct PanicTriggerSettingsView: View {
    @Binding var selection: Set<PanicTrigger>
    let onChange: () -> Void
    @Environment(\.calcTheme) private var theme
    @State private var infoTrigger: PanicTrigger?

    var body: some View {
        List {
            Section {
                ForEach(PanicTrigger.allCases) { trigger in
                    HStack(spacing: 12) {
                        Toggle(isOn: Binding(
                            get: { selection.contains(trigger) },
                            set: { enabled in
                                if enabled {
                                    selection.insert(trigger)
                                } else if selection.count > 1 {
                                    selection.remove(trigger)
                                }
                                onChange()
                            }
                        )) {
                            Label(trigger.title, systemImage: trigger.systemImage)
                        }
                        .tint(theme.vaultAccent)

                        Button {
                            infoTrigger = trigger
                        } label: {
                            Image(systemName: "info.circle")
                                .font(.title3)
                                .foregroundStyle(theme.vaultAccent)
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.borderless)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("How to use \(trigger.title)")
                    }
                }
            } footer: {
                Text("Choose at least one. Tap the info button beside a trigger to see the required motion.")
            }
            .listRowBackground(theme.vaultCard)
        }
        .settingsListSurface(theme)
        .navigationTitle("Panic Triggers")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $infoTrigger) { trigger in
            PanicTriggerInfoView(trigger: trigger)
        }
    }
}

private struct PanicTriggerInfoView: View {
    let trigger: PanicTrigger
    @Environment(\.calcTheme) private var theme

    private var instructions: String {
        switch trigger {
        case .shake:
            String(localized: "Give the device a firm shake while Memory is open.")
        case .faceDown:
            String(localized: "Place the screen face-down and keep it there for about 1.5 seconds.")
        case .flick:
            String(localized: "Make one sharp, forceful flick of the device.")
        case .flip:
            String(localized: "Turn the screen face-down, then face-up again within about 1.25 seconds.")
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Text(trigger.title)
                    .font(.system(.title2, design: .rounded).weight(.semibold))
                    .foregroundStyle(theme.primaryText)

                PanicMotionIllustration(trigger: trigger)
                    .frame(minHeight: 160)
                    .accessibilityHidden(true)

                Text(instructions)
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(theme.vaultSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .accessibilityLabel(instructions)

                Spacer()
            }
            .padding(.top, 28)
            .frame(maxWidth: .infinity)
            .background(theme.vaultBackground.ignoresSafeArea())
            .navigationTitle("How to use")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }
}

private struct PanicMotionIllustration: View {
    let trigger: PanicTrigger
    @Environment(\.calcTheme) private var theme

    var body: some View {
        switch trigger {
        case .shake:
            HStack(spacing: 22) {
                Image(systemName: "arrow.left")
                Image(systemName: "iphone.gen3")
                    .font(.largeTitle.weight(.light))
                Image(systemName: "arrow.right")
            }
            .font(.title.weight(.semibold))
            .foregroundStyle(theme.vaultAccent)

        case .faceDown:
            VStack(spacing: 10) {
                Image(systemName: "iphone.gen3")
                    .font(.largeTitle.weight(.light))
                Image(systemName: "arrow.down")
                    .font(.title2.weight(.semibold))
                Text("Hold")
                    .font(.headline)
            }
            .foregroundStyle(theme.vaultAccent)

        case .flick:
            HStack(spacing: 20) {
                Image(systemName: "iphone.gen3")
                    .font(.largeTitle.weight(.light))
                Image(systemName: "arrow.right")
                    .font(.title.weight(.semibold))
            }
            .foregroundStyle(theme.vaultAccent)

        case .flip:
            HStack(spacing: 14) {
                VStack(spacing: 8) {
                    Image(systemName: "iphone.gen3")
                        .font(.largeTitle.weight(.light))
                    Image(systemName: "arrow.down")
                        .font(.title3.weight(.semibold))
                }
                Image(systemName: "arrow.right")
                    .font(.title2.weight(.semibold))
                VStack(spacing: 8) {
                    Image(systemName: "iphone.gen3")
                        .font(.largeTitle.weight(.light))
                    Image(systemName: "arrow.up")
                        .font(.title3.weight(.semibold))
                }
            }
            .foregroundStyle(theme.vaultAccent)
        }
    }
}

private struct DecoyCodeSheet: View {
    let isChange: Bool
    let onSave: (String?, String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var currentCode = ""
    @State private var newCode = ""
    @State private var confirmCode = ""
    @State private var errorText: String?
    @State private var isSaving = false

    private var canSave: Bool {
        newCode.count >= 8 &&
        newCode == confirmCode &&
        (!isChange || currentCode.count >= 8)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if isChange {
                        SecureField("Current decoy code", text: $currentCode)
                            .vaultCodeField()
                    }
                    SecureField("New decoy code", text: $newCode)
                        .vaultCodeField()
                    SecureField("Confirm new code", text: $confirmCode)
                        .vaultCodeField()
                    VaultCodeStrengthMeter(code: newCode)
                } footer: {
                    Text("Use a code that is different from the real vault code. At least 8 characters.")
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(isChange ? "Change Decoy Code" : "Set Up Decoy Vault")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await save() }
                    }
                    .disabled(!canSave || isSaving)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() async {
        guard canSave else { return }
        isSaving = true
        errorText = nil
        do {
            try await onSave(isChange ? currentCode : nil, newCode)
            currentCode = ""
            newCode = ""
            confirmCode = ""
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
        isSaving = false
    }
}
