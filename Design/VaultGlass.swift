import SwiftUI

/// How strongly a glass surface reads. `selected` is the monochrome "on" state: a near-white
/// fill with a dark glyph, as the system player draws an active toggle.
enum VaultGlassProminence {
    case regular
    case selected
}

extension View {
    /// A frosted surface with a thin rim behind the view, in `shape`. Also sets the glyph colour
    /// for the prominence: white on regular glass, black on selected.
    ///
    /// iOS 26 and later draw system Liquid Glass, which owns refraction, the press response,
    /// Reduce Transparency, and Increase Contrast. Earlier versions draw a thin material with a
    /// 0.75pt rim and a faint top highlight, an opaque fill under Reduce Transparency, and a
    /// heavier rim under Increase Contrast.
    ///
    /// Chrome never calls `glassEffect`, a material, or `#available(iOS 26, *)` itself. Everything
    /// goes through this file so the two paths cannot drift.
    func vaultGlass<S: InsettableShape>(
        _ shape: S,
        prominence: VaultGlassProminence = .regular,
        interactive: Bool = false
    ) -> some View {
        modifier(VaultGlassSurface(shape: shape, prominence: prominence, interactive: interactive))
    }

    /// Ties a surface to a morph identity so a slot that gains a control can move from a circle
    /// to a capsule. iOS 26 only. Earlier systems animate the frame instead.
    func vaultGlassID(_ id: some Hashable & Sendable, in namespace: Namespace.ID) -> some View {
        modifier(VaultGlassIdentityGate(id: id, namespace: namespace))
    }
}

private struct VaultGlassIdentityGate<ID: Hashable & Sendable>: ViewModifier {
    let id: ID
    let namespace: Namespace.ID
    @Environment(\.vaultGlassForcesMaterial) private var forcesMaterial

    func body(content: Content) -> some View {
        if forcesMaterial {
            content
        } else if #available(iOS 26, *) {
            content.modifier(VaultGlassIdentity(id: id, namespace: namespace))
        } else {
            content
        }
    }
}

@available(iOS 26, *)
private struct VaultGlassIdentity<ID: Hashable & Sendable>: ViewModifier {
    let id: ID
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        content.glassEffectID(id, in: namespace)
    }
}

/// Groups nearby glass surfaces so they sample the backdrop together.
///
/// Keep `spacing` well below the visual gap between members. At equal values, iOS 26 glass
/// shapes lens into each other and read as one blob at rest.
struct VaultGlassGroup<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder var content: Content
    @Environment(\.vaultGlassForcesMaterial) private var forcesMaterial

    var body: some View {
        if forcesMaterial {
            content
        } else if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// Press, disabled, and selected feedback for chrome buttons.
///
/// `standalone` owns a glass circle that fills the button's frame. `member` sits inside a
/// capsule that owns the glass, so only the glyph reacts, and a selected member draws a white
/// disc behind a dark glyph.
///
/// Pressing scales to 0.9 on a short spring. Under Reduce Motion it dims instead. On iOS 26 a
/// standalone circle leaves the press to interactive glass and only dims its glyph. Disabled
/// buttons drop the glyph to 40% and keep the surface, so a group never changes shape.
struct VaultGlassButtonStyle: ButtonStyle {
    enum Role {
        case standalone
        case member
    }

    var role: Role
    var prominence: VaultGlassProminence = .regular

    func makeBody(configuration: Configuration) -> some View {
        VaultGlassButton(configuration: configuration, role: role, prominence: prominence)
    }
}

private struct VaultGlassButton: View {
    let configuration: ButtonStyleConfiguration
    let role: VaultGlassButtonStyle.Role
    let prominence: VaultGlassProminence

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.vaultGlassForcesMaterial) private var forcesMaterial

    var body: some View {
        Group {
            switch role {
            case .standalone:
                configuration.label
                    .opacity(glyphOpacity)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .vaultGlass(Circle(), prominence: prominence, interactive: true)
                    .contentShape(Circle())
                    .scaleEffect(usesSystemPress ? 1 : pressScale)
            case .member:
                memberGlyph
                    .opacity(glyphOpacity)
                    .scaleEffect(pressScale)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background {
                        if prominence == .selected {
                            Circle()
                                .fill(.white)
                                .padding(4)
                        }
                    }
                    .contentShape(Rectangle())
            }
        }
        .animation(
            reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.22, dampingFraction: 0.7),
            value: configuration.isPressed
        )
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: prominence)
    }

    @ViewBuilder
    private var memberGlyph: some View {
        if prominence == .selected {
            configuration.label.foregroundStyle(.black)
        } else {
            configuration.label
        }
    }

    private var usesSystemPress: Bool {
        if #available(iOS 26, *) {
            return !forcesMaterial
        }
        return false
    }

    private var pressScale: CGFloat {
        configuration.isPressed && !reduceMotion ? 0.9 : 1
    }

    private var glyphOpacity: Double {
        if !isEnabled { return 0.4 }
        guard configuration.isPressed else { return 1 }
        return reduceMotion || usesSystemPress ? 0.7 : 1
    }
}

private struct VaultGlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let prominence: VaultGlassProminence
    let interactive: Bool

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.vaultGlassForcesMaterial) private var forcesMaterial

    func body(content: Content) -> some View {
        let tinted = content.foregroundStyle(prominence == .selected ? Color.black : Color.white)
        if forcesMaterial {
            tinted.background { materialSurface }
        } else if #available(iOS 26, *) {
            tinted.glassEffect(systemGlass, in: shape)
        } else {
            tinted.background { materialSurface }
        }
    }

    @available(iOS 26, *)
    private var systemGlass: Glass {
        let glass: Glass = prominence == .selected ? .regular.tint(.white) : .regular
        return glass.interactive(interactive)
    }

    private var materialSurface: some View {
        ZStack {
            switch prominence {
            case .selected:
                shape.fill(.white.opacity(0.92))
            case .regular:
                if reduceTransparency {
                    shape.fill(Color(white: 0.14))
                } else {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(
                        LinearGradient(
                            colors: [.white.opacity(0.12), .clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                }
                shape.strokeBorder(.white.opacity(rimOpacity), lineWidth: rimWidth)
            }
        }
        .accessibilityHidden(true)
    }

    private var rimOpacity: Double {
        if contrast == .increased { return 0.5 }
        return reduceTransparency ? 0.3 : 0.22
    }

    private var rimWidth: CGFloat {
        contrast == .increased ? 1.5 : 0.75
    }
}

private extension EnvironmentValues {
    /// Lets previews show the iOS 18 surface on a newer simulator, where the system glass
    /// would otherwise always win.
    @Entry var vaultGlassForcesMaterial = false
}

#if DEBUG
private struct VaultGlassPreviewBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.95, green: 0.62, blue: 0.28), Color(red: 0.42, green: 0.25, blue: 0.62), .teal],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            HStack(spacing: 18) {
                ForEach(0..<14, id: \.self) { index in
                    Rectangle()
                        .fill(.white.opacity(index.isMultiple(of: 2) ? 0.55 : 0.15))
                        .frame(width: 10)
                }
            }
            .rotationEffect(.degrees(18))
        }
        .ignoresSafeArea()
    }
}

/// Each sample appears twice: system glass on top, the iOS 18 material underneath.
private struct VaultGlassPreview<Sample: View>: View {
    @ViewBuilder var sample: Sample

    var body: some View {
        ZStack {
            VaultGlassPreviewBackdrop()
            VStack(spacing: 40) {
                sample
                sample.environment(\.vaultGlassForcesMaterial, true)
            }
        }
        .environment(\.colorScheme, .dark)
    }
}

private struct VaultGlassCircleSample: View {
    var body: some View {
        VaultGlassGroup(spacing: 12) {
            HStack(spacing: 36) {
                Button("Skip back 10 seconds", systemImage: "10.arrow.trianglehead.counterclockwise") {}
                    .font(.system(size: 64 * 0.42, weight: .semibold))
                    .frame(width: 64, height: 64)
                Button("Pause", systemImage: "pause.fill") {}
                    .font(.system(size: 84 * 0.42, weight: .semibold))
                    .frame(width: 84, height: 84)
                Button("Skip forward 10 seconds", systemImage: "10.arrow.trianglehead.clockwise") {}
                    .font(.system(size: 64 * 0.42, weight: .semibold))
                    .frame(width: 64, height: 64)
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(VaultGlassButtonStyle(role: .standalone))
    }
}

private struct VaultGlassCapsuleSample: View {
    var selected: Bool = false

    var body: some View {
        HStack(spacing: 0) {
            Button("Brightness", systemImage: "sun.max.fill") {}
                .buttonStyle(VaultGlassButtonStyle(role: .member, prominence: selected ? .selected : .regular))
                .frame(width: 44, height: 44)
            Button("Volume", systemImage: "speaker.wave.2.fill") {}
                .buttonStyle(VaultGlassButtonStyle(role: .member))
                .frame(width: 44, height: 44)
            Button("Fill Screen", systemImage: "arrow.up.left.and.arrow.down.right") {}
                .buttonStyle(VaultGlassButtonStyle(role: .member))
                .frame(width: 44, height: 44)
            Button("Picture in Picture", systemImage: "pip.enter") {}
                .buttonStyle(VaultGlassButtonStyle(role: .member))
                .frame(width: 44, height: 44)
                .disabled(true)
        }
        .labelStyle(.iconOnly)
        .font(.body.weight(.semibold))
        .padding(.horizontal, 4)
        .vaultGlass(Capsule(), interactive: true)
    }
}

private struct VaultGlassSelectedSample: View {
    var body: some View {
        HStack(spacing: 24) {
            VaultGlassCapsuleSample(selected: true)
            Button("Close", systemImage: "xmark") {}
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .buttonStyle(VaultGlassButtonStyle(role: .standalone, prominence: .selected))
                .frame(width: 44, height: 44)
        }
    }
}

private struct VaultGlassAllSamples: View {
    var body: some View {
        VStack(spacing: 20) {
            VaultGlassCircleSample()
            VaultGlassCapsuleSample()
            VaultGlassSelectedSample()
        }
    }
}

#Preview("Circle") {
    VaultGlassPreview { VaultGlassCircleSample() }
}

#Preview("Capsule") {
    VaultGlassPreview { VaultGlassCapsuleSample() }
}

#Preview("Selected") {
    VaultGlassPreview { VaultGlassSelectedSample() }
}

#Preview("Reduce Transparency") {
    VaultGlassPreview { VaultGlassAllSamples() }
        .environment(\._accessibilityReduceTransparency, true)
}

#Preview("Increase Contrast") {
    VaultGlassPreview { VaultGlassAllSamples() }
        .environment(\._colorSchemeContrast, .increased)
}
#endif
