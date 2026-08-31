import SwiftUI

/// Slideshow speed controls, reachable from the slideshow itself rather than only from Settings.
struct SlideshowSettingsSheet: View {
    let mode: VaultSlideshowView.Mode
    let paths: VaultPaths
    /// Called after a change is saved so the running slideshow can pick up the new timing.
    var onChange: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var photoSlideshowSeconds: Double = 5
    @State private var videoPlaybackRate: Float = 1

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if mode == .photos {
                        Picker("Photo duration", selection: $photoSlideshowSeconds) {
                            ForEach([2.0, 1.5, 3.0, 5.0, 8.0, 10.0, 15.0, 30.0], id: \.self) { seconds in
                                Text("\(Int(seconds)) seconds").tag(seconds)
                            }
                        }
                        .onChange(of: photoSlideshowSeconds) { _, _ in save() }
                    } else {
                        Picker("Video speed", selection: $videoPlaybackRate) {
                            ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { rate in
                                Text(rate.formatted(.number.precision(.fractionLength(0...2))) + "×")
                                    .tag(rate)
                            }
                        }
                        .onChange(of: videoPlaybackRate) { _, _ in save() }
                    }
                } header: {
                    Text("Slideshow")
                } footer: {
                    Text(mode == .photos
                         ? "How long each photo stays on screen. Applies to the current photo too."
                         : "Playback rate for each video in the slideshow.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(CalcTheme.vaultBackground)
            .navigationTitle("Slideshow Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .presentationDetents([.height(240), .medium])
        .onAppear {
            let config = VaultConfig.load(from: paths)
            photoSlideshowSeconds = config.photoSlideshowSeconds
            videoPlaybackRate = config.videoPlaybackRate
        }
    }

    private func save() {
        var config = VaultConfig.load(from: paths)
        config.photoSlideshowSeconds = photoSlideshowSeconds
        config.videoPlaybackRate = videoPlaybackRate
        try? config.save(to: paths)
        onChange()
    }
}
