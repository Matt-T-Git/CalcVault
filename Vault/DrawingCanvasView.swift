import SwiftUI
import PencilKit
import UIKit

/// Owns its PKCanvasView and mirrors strokes into `drawing` so the parent stays in sync.
/// Parent-driven edits (clear / undo) are pushed back down in `updateUIView`.
struct DrawingCanvasView: UIViewRepresentable {
    @Binding var drawing: PKDrawing
    var tool: PKTool
    /// Changes only when the user picks a different tool, color, or size.
    var toolToken: Int
    var isEnabled: Bool
    var displaySize: CGSize
    var onStrokeBegin: () -> Void
    var onStrokeEnd: () -> Void

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = .anyInput
        canvas.tool = tool
        canvas.isUserInteractionEnabled = isEnabled
        canvas.accessibilityLabel = "Drawing canvas"
        canvas.accessibilityHint = "Use the drawing controls below to choose a tool and color."
        canvas.delegate = context.coordinator
        context.coordinator.appliedToolToken = toolToken
        if let basis = initialBasis {
            canvas.drawing = drawing.transformed(
                using: CGAffineTransform(scaleX: basis.width, y: basis.height)
            )
            context.coordinator.appliedCanvasSize = basis
        }
        context.coordinator.lastStoredData = drawing.dataRepresentation()
        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        context.coordinator.onStrokeBegin = onStrokeBegin
        context.coordinator.onStrokeEnd = onStrokeEnd
        context.coordinator.displaySize = displaySize
        if uiView.isUserInteractionEnabled != isEnabled {
            uiView.isUserInteractionEnabled = isEnabled
        }

        // Replacing the tool or the drawing while a stroke is ending wipes the ink
        // that PencilKit just committed.
        guard !context.coordinator.isUsingTool else { return }

        if context.coordinator.appliedToolToken != toolToken {
            uiView.tool = tool
            context.coordinator.appliedToolToken = toolToken
        }

        guard let basis = canvasBasis(of: uiView) else { return }
        let incoming = drawing.dataRepresentation()
        let sizeChanged = basis != context.coordinator.appliedCanvasSize
        guard incoming != context.coordinator.lastStoredData || sizeChanged else { return }

        context.coordinator.isApplyingExternalChange = true
        uiView.drawing = drawing.transformed(
            using: CGAffineTransform(scaleX: basis.width, y: basis.height)
        )
        context.coordinator.isApplyingExternalChange = false
        context.coordinator.lastStoredData = incoming
        context.coordinator.appliedCanvasSize = basis
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            drawing: $drawing,
            displaySize: displaySize,
            onStrokeBegin: onStrokeBegin,
            onStrokeEnd: onStrokeEnd
        )
    }

    private var initialBasis: CGSize? {
        displaySize.width > 1 && displaySize.height > 1 ? displaySize : nil
    }

    private func canvasBasis(of canvas: PKCanvasView) -> CGSize? {
        let bounds = canvas.bounds.size
        if bounds.width > 1, bounds.height > 1 { return bounds }
        return initialBasis
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        private let drawing: Binding<PKDrawing>
        var displaySize: CGSize
        var onStrokeBegin: () -> Void
        var onStrokeEnd: () -> Void
        var isApplyingExternalChange = false
        var isUsingTool = false
        var appliedToolToken: Int?
        var lastStoredData = Data()
        var appliedCanvasSize: CGSize = .zero

        init(
            drawing: Binding<PKDrawing>,
            displaySize: CGSize,
            onStrokeBegin: @escaping () -> Void,
            onStrokeEnd: @escaping () -> Void
        ) {
            self.drawing = drawing
            self.displaySize = displaySize
            self.onStrokeBegin = onStrokeBegin
            self.onStrokeEnd = onStrokeEnd
        }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            isUsingTool = true
            onStrokeBegin()
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            storeDrawing(from: canvasView)
            isUsingTool = false
            onStrokeEnd()
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard !isApplyingExternalChange else { return }
            storeDrawing(from: canvasView)
        }

        private func storeDrawing(from canvasView: PKCanvasView) {
            let bounds = canvasView.bounds.size
            let size = bounds.width > 1 && bounds.height > 1 ? bounds : displaySize
            guard size.width > 1, size.height > 1 else { return }
            let stored = canvasView.drawing.transformed(
                using: CGAffineTransform(
                    scaleX: 1 / size.width,
                    y: 1 / size.height
                )
            )
            lastStoredData = stored.dataRepresentation()
            appliedCanvasSize = size
            drawing.wrappedValue = stored
        }
    }
}

enum DrawingToolKind: String, CaseIterable, Identifiable {
    case pen = "Pen"
    case marker = "Marker"
    case eraser = "Eraser"

    var id: String { rawValue }

    func tool(color: Color, width: CGFloat) -> PKTool {
        switch self {
        case .pen:
            PKInkingTool(.pen, color: UIColor(color), width: width)
        case .marker:
            PKInkingTool(.marker, color: UIColor(color).withAlphaComponent(0.7), width: width * 1.6)
        case .eraser:
            PKEraserTool(.bitmap)
        }
    }
}

struct DrawingToolbar: View {
    @Binding var tool: DrawingToolKind
    @Binding var color: Color
    @Binding var lineWidth: CGFloat
    var showsInkTools: Bool = true
    @Environment(\.calcTheme) private var theme

    private let colors: [(name: String, color: Color)] = [
        ("White", .white), ("Black", .black), ("Red", .red), ("Orange", .orange),
        ("Yellow", .yellow), ("Green", .green), ("Blue", .blue), ("Purple", .purple)
    ]

    var body: some View {
        VStack(spacing: 12) {
            if showsInkTools {
                Picker("Tool", selection: $tool) {
                    ForEach(DrawingToolKind.allCases) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(colors, id: \.name) { swatch in
                        Button {
                            color = swatch.color
                            if tool == .eraser { tool = .pen }
                        } label: {
                            Circle()
                                .fill(swatch.color)
                                .frame(width: 28, height: 28)
                                .overlay {
                                    Circle()
                                        .stroke(color == swatch.color ? theme.vaultAccent : .clear, lineWidth: 2)
                                        .padding(-3)
                                }
                        }
                        .frame(width: 44, height: 44)
                        .accessibilityLabel("\(swatch.name) drawing color")
                        .accessibilityValue(color == swatch.color ? "Selected" : "Not selected")
                        .accessibilityAddTraits(color == swatch.color ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 2)
            }
            .disabled(showsInkTools && tool == .eraser)
            .opacity(showsInkTools && tool == .eraser ? 0.4 : 1)

            if showsInkTools {
                HStack {
                    Text("Size")
                        .font(.caption)
                        .foregroundStyle(theme.vaultSecondary)
                    Slider(value: $lineWidth, in: 2...28, step: 1)
                        .tint(theme.vaultAccent)
                        .accessibilityLabel("Drawing size")
                        .accessibilityValue("\(Int(lineWidth)) points")
                }
            }
        }
        .padding(.horizontal, 16)
    }
}
