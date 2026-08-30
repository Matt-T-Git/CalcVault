import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

/// One page of the media viewer. Each page decrypts its own item so neighbours can preload
/// while a swipe is in flight, and releases its player and temporary file when it scrolls away.
struct MediaPageView: View {
    let item: VaultItem
    let isActive: Bool
    let reloadToken: UUID
    let onTap: () -> Void
    let onDismiss: () -> Void
    let videoFillsScreen: Bool
    /// Surfaced to the viewer so playback controls can live outside the paging container,
    /// where they respect the safe area.
    @Binding var activePlayer: AVPlayer?

    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var videoURL: URL?
    @State private var errorText: String?
    @State private var isLoading = true
    @State private var dismissDrag: CGFloat = 0

    var body: some View {
        ZStack {
            Color.black

            if item.mediaType == .file {
                DocumentPreviewView(item: item, isActive: isActive)
            } else if let image {
                ProtectedImageView(image: image, contentMode: .scaleAspectFit)
                    .aspectRatio(image.size, contentMode: .fit)
                    .scaleEffect(dismissScale)
                    .offset(y: dismissDrag)
                    .transition(.opacity)
                    // Simultaneous so a horizontal swipe still pages: the paging container only
                    // moves on horizontal drags, leaving vertical ones to this gesture.
                    .simultaneousGesture(swipeToDismiss)
            } else if let player {
                ProtectedVideoLayerView(
                    player: player,
                    videoGravity: videoFillsScreen ? .resizeAspectFill : .resizeAspect
                )
                    .transition(.opacity)
            } else if let errorText {
                Text(errorText)
                    .font(.footnote)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding()
            } else if isLoading {
                ProgressView().tint(.white)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: image != nil)
        .animation(.easeInOut(duration: 0.25), value: player != nil)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .task(id: reloadToken) { await load() }
        .onChange(of: isActive) { _, active in
            if let player {
                if active {
                    player.play()
                } else {
                    player.pause()
                }
            }
            publishActivePlayer()
        }
        .onDisappear(perform: cleanUp)
    }

    /// Shrinks slightly as the photo is pulled away, so the drag reads as a dismissal.
    private var dismissScale: CGFloat {
        max(1 - abs(dismissDrag) / 1400, 0.88)
    }

    private var swipeToDismiss: some Gesture {
        DragGesture(minimumDistance: 18)
            .onChanged { value in
                guard abs(value.translation.height) > abs(value.translation.width) else { return }
                dismissDrag = value.translation.height
            }
            .onEnded { value in
                let isVertical = abs(value.translation.height) > abs(value.translation.width)
                let flung = value.predictedEndTranslation.height > 260
                if isVertical, dismissDrag > 130 || flung {
                    onDismiss()
                } else {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        dismissDrag = 0
                    }
                }
            }
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorText = nil
        image = nil
        cleanUp()

        guard item.mediaType != .file else {
            isLoading = false
            return
        }

        do {
            switch item.mediaType {
            case .image:
                let data = try await VaultStore.shared.decryptItemData(item)
                try Task.checkCancellation()
                guard let decoded = UIImage(data: data) else {
                    errorText = "Could not display image."
                    isLoading = false
                    return
                }
                image = decoded

            case .video:
                let url = try await VaultTempExport.decryptToTempFile(item)
                try Task.checkCancellation()
                videoURL = url
                let newPlayer = AVPlayer(url: url)
                newPlayer.volume = VaultConfig.load().videoVolume
                player = newPlayer
                if isActive {
                    newPlayer.play()
                }
                publishActivePlayer()

            case .file:
                break
            }
        } catch is CancellationError {
            return
        } catch {
            errorText = error.localizedDescription
        }

        isLoading = false
    }

    /// Only the active page owns the shared control target. The identity check stops a page that
    /// is being swiped away from clearing the player its successor just published.
    @MainActor
    private func publishActivePlayer() {
        if isActive {
            activePlayer = player
        } else if activePlayer === player {
            activePlayer = nil
        }
    }

    @MainActor
    private func cleanUp() {
        if activePlayer === player {
            activePlayer = nil
        }
        player?.pause()
        player = nil
        if let videoURL {
            VaultTempExport.removeTempFile(videoURL)
            self.videoURL = nil
        }
    }
}
