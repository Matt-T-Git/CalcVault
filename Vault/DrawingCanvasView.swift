import SwiftUI
import PencilKit
import UIKit

/// Owns its PKCanvasView and mirrors strokes into `drawing` so the parent stays in sync.
/// Parent-driven edits (clear / undo) are pushed back down in `updateUIView`.
struct DrawingCanvasView: UIViewRepresentable {
    @Binding var drawing: PKDrawing
    var tool: PKTool
    var isEnabled: Bool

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
        canvas.drawing = drawing
        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        uiView.tool = tool
        uiView.isUserInteractionEnabled = isEnabled

        if uiView.drawing.strokes.count != drawing.strokes.count {
            context.coordinator.isApplyingExternalChange = true
            uiView.drawing = drawing
            context.coordinator.isApplyingExternalChange = false
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(drawing: $drawing)
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        private let drawing: Binding<PKDrawing>
        var isApplyingExternalChange = false

        init(drawing: Binding<PKDrawing>) {
            self.drawing = drawing
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard !isApplyingExternalChange else { return }
            drawing.wrappedValue = canvasView.drawing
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
    @Environment(\.calcTheme) private var theme

    private let colors: [(name: String, color: Color)] = [
        ("White", .white), ("Black", .black), ("Red", .red), ("Orange", .orange),
        ("Yellow", .yellow), ("Green", .green), ("Blue", .blue), ("Purple", .purple)
    ]

    var body: some View {
        VStack(spacing: 12) {
            Picker("Tool", selection: $tool) {
                ForEach(DrawingToolKind.allCases) { kind in
                    Text(kind.rawValue).tag(kind)
                }
            }
            .pickerStyle(.segmented)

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
            .disabled(tool == .eraser)
            .opacity(tool == .eraser ? 0.4 : 1)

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
        .padding(.horizontal, 16)
    }
}
