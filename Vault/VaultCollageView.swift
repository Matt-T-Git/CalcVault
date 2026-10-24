import SwiftUI

/// Plays photos four at a time. Videos are not included.
struct VaultCollageView: View {
    let items: [VaultItem]
    let store: VaultStore
    let paths: VaultPaths

    @Environment(\.dismiss) private var dismiss
    @Environment(AppSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    @State private var images: [UUID: UIImage] = [:]
    @State private var isPlaying = true
    @State private var errorText: String?

    private var pageCount: Int {
        max(1, Int(ceil(Double(items.count) / 4)))
    }

    private var pageItems: [VaultItem] {
        let start = page * 4
        guard start < items.count else { return [] }
        return Array(items[start..<min(start + 4, items.count)])
    }

    private var photoDuration: Duration {
        .seconds(VaultConfig.load(from: paths).photoSlideshowSeconds)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let errorText {
                ContentUnavailableView(
                    "Unable to Play",
                    systemImage: "exclamationmark.triangle",
                    description: Text(errorText)
                )
                .foregroundStyle(.white)
            } else {
                collage
                    .padding(12)
            }
            controls
        }
        .task(id: page) {
            await loadPage()
        }
        .task(id: AdvanceKey(page: page, isPlaying: isPlaying)) {
            guard isPlaying, errorText == nil, !pageItems.isEmpty else { return }
            try? await Task.sleep(for: photoDuration)
            guard !Task.isCancelled else { return }
            advance()
        }
        .onReceive(NotificationCenter.default.publisher(for: .vaultDidLock)) { _ in
            dismiss()
        }
        .protectFromScreenCapture(enabled: session.screenCaptureProtectionEnabled)
    }

    private struct AdvanceKey: Hashable {
        let page: Int
        let isPlaying: Bool
    }

    private var collage: some View {
        let slots = pageItems
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                cell(slots, index: 0)
                cell(slots, index: 1)
            }
            HStack(spacing: 8) {
                cell(slots, index: 2)
                cell(slots, index: 3)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Collage")
        .accessibilityValue(positionLabel)
    }

    @ViewBuilder
    private func cell(_ slots: [VaultItem], index: Int) -> some View {
        ZStack {
            Color.white.opacity(0.08)
            if slots.indices.contains(index) {
                let item = slots[index]
                if let image = images[item.id] {
                    ProtectedImageView(image: image, contentMode: .scaleAspectFill)
                } else {
                    ProgressView()
                        .tint(.white)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(!slots.indices.contains(index))
        .accessibilityLabel(slots.indices.contains(index) ? slots[index].displayName : "")
    }

    private var controls: some View {
        VStack {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("Close collage")

                Spacer()

                Text(positionLabel)
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(.ultraThinMaterial, in: Capsule())
                    .accessibilityLabel("Collage position")
                    .accessibilityValue(positionLabel)
            }
            .foregroundStyle(.white)
            .padding()

            Spacer()

            HStack(spacing: 34) {
                Button { previous() } label: {
                    Image(systemName: "backward.fill")
                }
                .accessibilityLabel("Previous photos")

                Button { isPlaying.toggle() } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2.weight(.semibold))
                        .frame(minWidth: 58, minHeight: 58)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel(isPlaying ? "Pause collage" : "Play collage")

                Button { advance() } label: {
                    Image(systemName: "forward.fill")
                }
                .accessibilityLabel("Next photos")
            }
            .font(.title3.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.bottom, 28)
        }
    }

    private var positionLabel: String {
        guard !items.isEmpty else { return "0 of 0" }
        let start = page * 4 + 1
        let end = min(page * 4 + 4, items.count)
        if start == end {
            return "\(start) of \(items.count)"
        }
        return "\(start)–\(end) of \(items.count)"
    }

    private func advance() {
        let next = (page + 1) % pageCount
        if reduceMotion {
            page = next
        } else {
            withAnimation(.easeInOut(duration: 0.25)) {
                page = next
            }
        }
    }

    private func previous() {
        let next = (page - 1 + pageCount) % pageCount
        if reduceMotion {
            page = next
        } else {
            withAnimation(.easeInOut(duration: 0.25)) {
                page = next
            }
        }
    }

    private func loadPage() async {
        errorText = nil
        do {
            for item in pageItems where images[item.id] == nil {
                let data = try await store.decryptItemData(item)
                try Task.checkCancellation()
                guard let image = UIImage(data: data) else { continue }
                images[item.id] = image
            }
        } catch is CancellationError {
            return
        } catch {
            errorText = error.localizedDescription
        }
    }
}
