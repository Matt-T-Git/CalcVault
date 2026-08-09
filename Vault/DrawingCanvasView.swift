import SwiftUI
import PencilKit
import UIKit

struct DrawingCanvasView: UIViewRepresentable {
    @Binding var canvasView: PKCanvasView
    var isEnabled: Bool

    func makeUIView(context: Context) -> PKCanvasView {
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        canvasView.drawingPolicy = .anyInput
        canvasView.tool = PKInkingTool(.pen, color: .systemOrange, width: 8)
        canvasView.isUserInteractionEnabled = isEnabled
        return canvasView
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        uiView.isUserInteractionEnabled = isEnabled
    }
}

enum DrawingToolKind: String, CaseIterable, Identifiable {
    case pen = "Pen"
    case marker = "Marker"
    case eraser = "Eraser"

    var id: String { rawValue }
}

struct DrawingToolbar: View {
    @Binding var tool: DrawingToolKind
    @Binding var color: Color
    @Binding var lineWidth: CGFloat
    var onChange: () -> Void

    private let colors: [Color] = [
        .white, .black, .red, .orange, .yellow, .green, .blue, .purple
    ]

    var body: some View {
        VStack(spacing: 12) {
            Picker("Tool", selection: $tool) {
                ForEach(DrawingToolKind.allCases) { kind in
                    Text(kind.rawValue).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: tool) { _, _ in onChange() }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(colors, id: \.self) { swatch in
                        Circle()
                            .fill(swatch)
                            .frame(width: 28, height: 28)
                            .overlay {
                                Circle()
                                    .stroke(color == swatch ? CalcTheme.vaultAccent : .clear, lineWidth: 2)
                                    .padding(-3)
                            }
                            .onTapGesture {
                                color = swatch
                                if tool == .eraser { tool = .pen }
                                onChange()
                            }
                    }
                }
                .padding(.horizontal, 2)
            }
            .disabled(tool == .eraser)
            .opacity(tool == .eraser ? 0.4 : 1)

            HStack {
                Text("Size")
                    .font(.caption)
                    .foregroundStyle(CalcTheme.vaultSecondary)
                Slider(value: $lineWidth, in: 2...28, step: 1)
                    .tint(CalcTheme.vaultAccent)
                    .onChange(of: lineWidth) { _, _ in onChange() }
            }
        }
        .padding(.horizontal, 16)
    }
}
