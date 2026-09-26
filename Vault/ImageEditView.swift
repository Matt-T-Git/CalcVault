import SwiftUI
import PencilKit
import UIKit

/// Crop, draw, redact, label, and adjust an encrypted vault photo, then overwrite it or save a new photo.
struct ImageEditView: View {
    enum SaveOutcome: Sendable {
        case overwritten
        case savedAsNew
    }

    private enum LabelGesture {
        case move
        case scale
    }

    enum EditMode: String, CaseIterable, Identifiable {
        case crop = "Crop"
        case draw = "Draw"
        case redact = "Redact"
        case text = "Text"
        case adjust = "Adjust"

        var id: String { rawValue }
    }

    @Environment(AppSession.self) private var session
    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How close a drag has to start to a corner to resize rather than move the crop.
    private static let handleGrabRadius: CGFloat = 32
    private static let previewMaxPixel: CGFloat = 1600

    let item: VaultItem
    let store: VaultStore
    var onSaved: (SaveOutcome) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var history = PhotoEditHistory()
    @State private var sourceImage: UIImage?
    @State private var previewImage: UIImage?
    @State private var previewToken = 0
    @State private var mode: EditMode = .crop
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorText: String?
    @State private var showSaveChoice = false
    @State private var dragStartCrop: CGRect?
    @State private var activeHandle: CropDragHandle?
    @State private var labelDragStart: CGPoint?
    @State private var labelScaleStart: Double?
    @State private var labelGesture: LabelGesture?
    @State private var selectedLabelID: UUID?
    @FocusState private var labelFieldFocused: Bool
    @State private var isTracingRedaction = false

    @State private var drawingTool: DrawingToolKind = .pen
    @State private var drawingColor: Color = .orange
    @State private var drawingToolToken = 0
    @State private var drawingWidth: CGFloat = 8
    @State private var redactionStyle: RedactionStyle = .blur

    init(
        item: VaultItem,
        store: VaultStore = .shared,
        onSaved: @escaping (SaveOutcome) async -> Void
    ) {
        self.item = item
        self.store = store
        self.onSaved = onSaved
    }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.vaultBackground.ignoresSafeArea()

                if isLoading {
                    ProgressView()
                        .tint(theme.vaultAccent)
                        .accessibilityLabel("Loading \(item.displayName)")
                } else if let image = previewImage ?? sourceImage {
                    VStack(spacing: 14) {
                        modeBar

                        editorCanvas(image)
                            .padding(.horizontal, 16)

                        modeTools

                        if let errorText {
                            Text(errorText)
                                .font(.footnote)
                                .foregroundStyle(.red.opacity(0.9))
                                .padding(.horizontal)
                                .accessibilityAddTraits(.isStaticText)
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.top, 8)
                } else {
                    ContentUnavailableView(
                        "Unable to Edit",
                        systemImage: "crop",
                        description: Text(errorText ?? "Could not load this image.")
                    )
                    .accessibilityLabel("Unable to edit \(item.displayName). \(errorText ?? "Could not load this image.")")
                }
            }
            .navigationTitle("Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                if #available(iOS 26, *) {
                    ToolbarSpacer(.fixed, placement: .topBarLeading)
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: undoEdit) {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .accessibilityLabel("Undo") // [VERIFY]
                    .disabled(!history.canUndo || isSaving)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Reset", action: resetEdits)
                        .disabled(!hasEdits || isSaving)
                }
                if #available(iOS 26, *) {
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        presentSaveChoice()
                    } label: {
                        if isSaving {
                            ProgressView().tint(theme.vaultAccent)
                        } else {
                            Text("Save")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(sourceImage == nil || isSaving)
                    .accessibilityLabel("Save")
                    .accessibilityValue(isSaving ? "Saving" : "")
                }
                ToolbarItem(placement: .keyboard) {
                    Button("Done") { labelFieldFocused = false }
                }
            }
        }
        .overlay {
            if showSaveChoice {
                saveChoiceDialog
                    .transition(.themedDialog)
            }
        }
        .animation(reduceMotion ? nil : CalcTheme.spring, value: showSaveChoice)
        .task {
            await load()
        }
        .task(id: previewToken) {
            guard previewToken > 0 else { return }
            await updatePreview()
        }
        .onChange(of: mode) { _, newMode in
            if newMode != .text {
                labelFieldFocused = false
            }
            invalidatePreview()
        }
        .onChange(of: drawingTool) { _, _ in
            drawingToolToken += 1
        }
        .onChange(of: drawingWidth) { _, _ in
            drawingToolToken += 1
        }
        .onChange(of: drawingColor) { _, newColor in
            drawingToolToken += 1
            guard mode == .text, let id = selectedLabelID,
                  let index = history.session.labels.firstIndex(where: { $0.id == id }) else { return }
            history.recordContinuousChange(key: "labelColor-\(id.uuidString)") { _ in }
            history.session.labels[index].apply(newColor)
        }
        .protectFromScreenCapture(enabled: session.screenCaptureProtectionEnabled)
    }

    private var modeBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(EditMode.allCases) { editMode in
                    let isSelected = mode == editMode
                    Button {
                        mode = editMode
                    } label: {
                        Text(editMode.rawValue)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(isSelected ? theme.accentForeground : theme.primaryText)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(isSelected ? theme.vaultAccent : theme.vaultCard))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private var modeTools: some View {
        switch mode {
        case .crop:
            aspectPicker
            straightenSlider
            cropTools
        case .draw:
            DrawingToolbar(
                tool: $drawingTool,
                color: $drawingColor,
                lineWidth: $drawingWidth
            )
            drawTools
        case .redact:
            redactionStylePicker
            brushSizeSlider
        case .text:
            TextField("Label", text: labelText)
                .textFieldStyle(.roundedBorder)
                .focused($labelFieldFocused)
                .submitLabel(.done)
                .onSubmit { labelFieldFocused = false }
                .padding(.horizontal, 16)
            Button("Add label", systemImage: "plus", action: addLabel)
                .padding(.horizontal, 16)
            DrawingToolbar(
                tool: $drawingTool,
                color: $drawingColor,
                lineWidth: $drawingWidth,
                showsInkTools: false
            )
        case .adjust:
            adjustmentSliders
        }
    }

    private var aspectPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(AspectPreset.allCases) { preset in
                    let isSelected = history.session.aspect == preset
                    Button {
                        selectAspect(preset)
                    } label: {
                        Text(preset.rawValue)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(isSelected ? theme.accentForeground : theme.primaryText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(isSelected ? theme.vaultAccent : theme.vaultCard))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var straightenSlider: some View {
        labeledSlider(
            "Straighten",
            value: $history.session.straighten,
            range: -20...20,
            step: 0.5,
            accessibilityValue: "\(Int(history.session.straighten.rounded())) degrees"
        ) { old, new in
            guard old != new else { return }
            history.recordContinuousChange(key: "straighten") { $0.straighten = old }
            invalidatePreview()
        }
    }

    private var adjustmentSliders: some View {
        VStack(spacing: 12) {
            labeledSlider(
                "Brightness",
                value: $history.session.brightness,
                range: -0.5...0.5,
                step: 0.01,
                accessibilityValue: brightnessValue
            ) { old, new in
                guard old != new else { return }
                history.recordContinuousChange(key: "brightness") { $0.brightness = old }
                invalidatePreview()
            }
            labeledSlider(
                "Contrast",
                value: $history.session.contrast,
                range: 0.5...1.5,
                step: 0.01,
                accessibilityValue: contrastValue
            ) { old, new in
                guard old != new else { return }
                history.recordContinuousChange(key: "contrast") { $0.contrast = old }
                invalidatePreview()
            }
            labeledSlider(
                "Exposure",
                value: $history.session.exposure,
                range: -2...2,
                step: 0.05,
                accessibilityValue: exposureValue
            ) { old, new in
                guard old != new else { return }
                history.recordContinuousChange(key: "exposure") { $0.exposure = old }
                invalidatePreview()
            }
        }
    }

    private var redactionStylePicker: some View {
        Picker("Redaction", selection: $redactionStyle) {
            ForEach(RedactionStyle.allCases) { style in
                Text(style.rawValue).tag(style)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .accessibilityLabel("Redaction style")
    }

    private var brushSizeSlider: some View {
        HStack {
            Text("Size")
                .font(.caption)
                .foregroundStyle(theme.vaultSecondary)
            Slider(value: $drawingWidth, in: 2...28, step: 1)
                .tint(theme.vaultAccent)
                .accessibilityLabel("Brush size")
                .accessibilityValue("\(Int(drawingWidth)) points")
        }
        .padding(.horizontal, 16)
    }

    private var cropTools: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                editButton("Rotate left", systemImage: "rotate.left") {
                    rotate(clockwise: false)
                }
                editButton("Rotate right", systemImage: "rotate.right") {
                    rotate(clockwise: true)
                }
                editButton("Flip horizontal", systemImage: "arrow.left.and.right") {
                    flipHorizontally()
                }
                editButton("Flip vertical", systemImage: "arrow.up.and.down") {
                    flipVertically()
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var drawTools: some View {
        HStack(spacing: 18) {
            editButton("Clear ink", systemImage: "eraser") {
                guard !history.session.ink.strokes.isEmpty else { return }
                history.pushDiscrete()
                history.session.ink = PKDrawing()
                invalidatePreview()
                Haptics.keyTap()
            }
            .disabled(history.session.ink.strokes.isEmpty)
            .opacity(history.session.ink.strokes.isEmpty ? 0.45 : 1)
        }
        .padding(.horizontal, 16)
    }

    private func labeledSlider(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        accessibilityValue: String,
        onChange: @escaping (Double, Double) -> Void
    ) -> some View {
        HStack {
            Text(title)
                .font(.caption)
                .foregroundStyle(theme.vaultSecondary)
                .frame(width: 88, alignment: .leading)
            Slider(value: value, in: range, step: step)
                .tint(theme.vaultAccent)
                .accessibilityLabel(title)
                .accessibilityValue(accessibilityValue)
        }
        .padding(.horizontal, 16)
        .onChange(of: value.wrappedValue, onChange)
    }

    private var brightnessValue: String {
        String(format: "%+.2f", history.session.brightness)
    }

    private var contrastValue: String {
        String(format: "%.2f", history.session.contrast)
    }

    private var exposureValue: String {
        String(format: "%+.2f EV", history.session.exposure)
    }

    private func editButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(theme.primaryText)
            .frame(minWidth: 92)
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.vaultCard))
        }
        .buttonStyle(.plain)
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityIdentifier("imageEdit.\(title.lowercased().replacingOccurrences(of: " ", with: "_"))")
    }

    private func editorCanvas(_ image: UIImage) -> some View {
        GeometryReader { geo in
            let fitted = fittedImageRect(imageSize: image.size, in: geo.size)
            ZStack {
                Color.black.opacity(0.35)

                ProtectedImageView(image: image, contentMode: .scaleAspectFit)
                    .frame(width: fitted.width, height: fitted.height)
                    .overlay {
                        if mode == .draw {
                            DrawingCanvasView(
                                drawing: inkBinding,
                                tool: drawingTool.tool(color: drawingColor, width: drawingWidth),
                                toolToken: drawingToolToken,
                                isEnabled: !isSaving,
                                displaySize: fitted.size,
                                onStrokeBegin: { history.pushDiscrete() },
                                onStrokeEnd: {
                                    history.discardUnchangedUndo()
                                }
                            )
                        }
                    }
                    .position(x: fitted.midX, y: fitted.midY)

                if mode == .redact {
                    Color.clear
                        .frame(width: fitted.width, height: fitted.height)
                        .position(x: fitted.midX, y: fitted.midY)
                        .contentShape(Rectangle())
                        .gesture(redactionDrag(fitted: fitted))
                        .accessibilityElement()
                        .accessibilityLabel("Redaction canvas")
                        .accessibilityHint("Draw over faces, text, or plates to hide them.")
                }

                if isTracingRedaction, let stroke = history.session.redactions.last {
                    redactionTrace(stroke, in: fitted)
                        .accessibilityHidden(true)
                }

                if mode == .text {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { labelFieldFocused = false }
                        .accessibilityHidden(true)
                }

                ForEach(history.session.labels) { label in
                    if label.isVisible || (mode == .text && label.id == selectedLabelID) {
                        photoLabel(label, in: fitted)
                    }
                }

                if mode == .crop {
                    cropOverlay(in: fitted)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .frame(maxHeight: .infinity)
    }

    private var inkBinding: Binding<PKDrawing> {
        Binding(
            get: { history.session.ink },
            set: { history.session.ink = $0 }
        )
    }

    private func cropOverlay(in fitted: CGRect) -> some View {
        ZStack {
            CropMask(cropRect: cropRect(in: fitted))
                .fill(style: FillStyle(eoFill: true))
                .foregroundStyle(.black.opacity(0.55))
                .allowsHitTesting(false)

            CropRectangle(cropRect: cropRect(in: fitted))
                .stroke(theme.vaultAccent, lineWidth: 2)

            ForEach(CropHandleCorner.allCases) { corner in
                Circle()
                    .fill(.white)
                    .frame(width: 18, height: 18)
                    .frame(width: 44, height: 44)
                    .accessibilityElement()
                    .accessibilityLabel("\(corner.title) crop handle")
                    .accessibilityValue("Adjusts the crop boundary")
                    .accessibilityIdentifier("imageEdit.crop.\(corner.title.replacingOccurrences(of: " ", with: "_").lowercased())")
                    .accessibilityAdjustableAction { direction in
                        adjustCrop(corner: corner, direction: direction)
                    }
                    .position(corner.point(in: cropRect(in: fitted)))
            }
        }
        .contentShape(Rectangle())
        .gesture(cropDrag(fitted: fitted))
        .accessibilityAction(named: "Move crop up") { moveCrop(dx: 0, dy: -0.02) }
        .accessibilityAction(named: "Move crop down") { moveCrop(dx: 0, dy: 0.02) }
        .accessibilityAction(named: "Move crop left") { moveCrop(dx: -0.02, dy: 0) }
        .accessibilityAction(named: "Move crop right") { moveCrop(dx: 0.02, dy: 0) }
    }

    private func photoLabel(_ label: PhotoLabel, in fitted: CGRect) -> some View {
        let frame = labelFrame(label, in: fitted)
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let isSelected = mode == .text && selectedLabelID == label.id
        let number = (history.session.labels.firstIndex { $0.id == label.id } ?? 0) + 1
        return ZStack {
            Text(label.text)
                .font(Font(PhotoLabelMetrics.uiFont(text: label.text, in: fitted.size, scale: label.scale)))
                .foregroundStyle(label.color)
                .position(center)
                .onTapGesture {
                    guard mode == .text else { return }
                    selectedLabelID = label.id
                    labelFieldFocused = true
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Label \(number)")
                .accessibilityValue(label.text)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityAction(named: "Move up") { nudgeLabel(label.id, dx: 0, dy: -0.02) }
                .accessibilityAction(named: "Move down") { nudgeLabel(label.id, dx: 0, dy: 0.02) }
                .accessibilityAction(named: "Move left") { nudgeLabel(label.id, dx: -0.02, dy: 0) }
                .accessibilityAction(named: "Move right") { nudgeLabel(label.id, dx: 0.02, dy: 0) }
                .accessibilityAction(named: "Increase text size") { resizeLabel(label.id, by: 1.15) }
                .accessibilityAction(named: "Decrease text size") { resizeLabel(label.id, by: 1 / 1.15) }

            if isSelected {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(theme.vaultAccent, lineWidth: 1.5)
                    .frame(width: frame.width, height: frame.height)
                    .position(center)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                Color.clear
                    .frame(width: frame.width, height: frame.height)
                    .contentShape(Rectangle())
                    .position(center)
                    .onTapGesture {
                        selectedLabelID = label.id
                        labelFieldFocused = false
                    }
                    .gesture(labelDrag(label.id, fitted: fitted))
                    .simultaneousGesture(labelMagnify(label.id))

                ForEach(CropHandleCorner.allCases) { corner in
                    textHandle(corner, labelID: label.id, frame: frame, fitted: fitted)
                }
            }
        }
        .allowsHitTesting(mode == .text)
    }

    private func textHandle(
        _ corner: CropHandleCorner,
        labelID: UUID,
        frame: CGRect,
        fitted: CGRect
    ) -> some View {
        Circle()
            .fill(.white)
            .frame(width: 18, height: 18)
            .overlay {
                Circle().stroke(Color.black.opacity(0.45), lineWidth: 1)
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .position(corner.point(in: frame))
            .highPriorityGesture(labelResize(labelID, fitted: fitted))
            .accessibilityElement()
            .accessibilityLabel("\(corner.title) text handle")
            .accessibilityValue("Adjusts the text size")
            .accessibilityAdjustableAction { direction in
                resizeLabel(labelID, by: direction == .increment ? 1.1 : 0.9)
            }
    }

    private func redactionTrace(_ stroke: RedactionStroke, in fitted: CGRect) -> some View {
        Path { path in
            guard let first = stroke.points.first else { return }
            path.move(to: CGPoint(
                x: fitted.minX + first.x * fitted.width,
                y: fitted.minY + first.y * fitted.height
            ))
            for point in stroke.points.dropFirst() {
                path.addLine(to: CGPoint(
                    x: fitted.minX + point.x * fitted.width,
                    y: fitted.minY + point.y * fitted.height
                ))
            }
        }
        .stroke(
            Color.white.opacity(0.9),
            style: StrokeStyle(lineWidth: drawingWidth, lineCap: .round, lineJoin: .round)
        )
        .allowsHitTesting(false)
    }

    private func cropRect(in fitted: CGRect) -> CGRect {
        let crop = history.session.crop
        return CGRect(
            x: fitted.minX + crop.minX * fitted.width,
            y: fitted.minY + crop.minY * fitted.height,
            width: crop.width * fitted.width,
            height: crop.height * fitted.height
        )
    }

    /// One gesture for both moving and resizing. Which of the two a drag performs is decided once,
    /// from where it began, so the crop cannot change hands part-way through.
    private func cropDrag(fitted: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if dragStartCrop == nil {
                    history.pushDiscrete()
                    dragStartCrop = history.session.crop
                    activeHandle = handle(grabbedAt: value.startLocation, in: cropRect(in: fitted))
                }
                guard let start = dragStartCrop, let activeHandle else { return }

                let dx = value.translation.width / fitted.width
                let dy = value.translation.height / fitted.height

                switch activeHandle {
                case .corner(let corner):
                    history.session.crop = history.session.resizedCrop(
                        from: start,
                        corner: corner,
                        dx: dx,
                        dy: dy,
                        imageSize: currentImageSize
                    )
                case .move:
                    var next = start
                    next.origin.x = clamp(start.origin.x + dx, min: 0, max: 1 - start.width)
                    next.origin.y = clamp(start.origin.y + dy, min: 0, max: 1 - start.height)
                    history.session.crop = next
                }
            }
            .onEnded { _ in
                dragStartCrop = nil
                activeHandle = nil
                history.discardUnchangedUndo()
            }
    }

    /// Corners take priority within grabbing range, so a drag that starts on a handle resizes;
    /// anything else moves the crop.
    private func handle(grabbedAt point: CGPoint, in rect: CGRect) -> CropDragHandle {
        let nearest = CropHandleCorner.allCases.min {
            $0.point(in: rect).distance(to: point) < $1.point(in: rect).distance(to: point)
        }
        if let nearest, nearest.point(in: rect).distance(to: point) <= Self.handleGrabRadius {
            return .corner(nearest)
        }
        return .move
    }

    private func adjustCrop(
        corner: CropHandleCorner,
        direction: AccessibilityAdjustmentDirection
    ) {
        let amount: CGFloat = direction == .increment ? 0.02 : -0.02
        let horizontal: CGFloat
        let vertical: CGFloat
        switch corner {
        case .topLeft:
            horizontal = -amount
            vertical = -amount
        case .topRight:
            horizontal = amount
            vertical = -amount
        case .bottomLeft:
            horizontal = -amount
            vertical = amount
        case .bottomRight:
            horizontal = amount
            vertical = amount
        }
        history.pushDiscrete()
        history.session.crop = history.session.resizedCrop(
            from: history.session.crop,
            corner: corner,
            dx: horizontal,
            dy: vertical,
            imageSize: currentImageSize
        )
        history.discardUnchangedUndo()
    }

    private func moveCrop(dx: CGFloat, dy: CGFloat) {
        history.pushDiscrete()
        var crop = history.session.crop
        crop.origin.x = clamp(crop.origin.x + dx, min: 0, max: 1 - crop.width)
        crop.origin.y = clamp(crop.origin.y + dy, min: 0, max: 1 - crop.height)
        history.session.crop = crop
        history.discardUnchangedUndo()
    }

    private func selectAspect(_ preset: AspectPreset) {
        history.pushDiscrete()
        history.session.setAspect(preset, imageSize: currentImageSize)
        history.discardUnchangedUndo()
    }

    private func rotate(clockwise: Bool) {
        guard let sourceImage else { return }
        history.pushDiscrete()
        history.session.rotate(clockwise: clockwise, sourceSize: sourceImage.size)
        invalidatePreview()
        Haptics.keyTap()
    }

    private func flipHorizontally() {
        history.pushDiscrete()
        history.session.flipHorizontally()
        invalidatePreview()
        Haptics.keyTap()
    }

    private func flipVertically() {
        history.pushDiscrete()
        history.session.flipVertically()
        invalidatePreview()
        Haptics.keyTap()
    }

    private var hasEdits: Bool {
        history.session != PhotoEditSession()
    }

    private func undoEdit() {
        history.undo()
        invalidatePreview()
        Haptics.keyTap()
    }

    private func resetEdits() {
        guard hasEdits else { return }
        history.reset()
        invalidatePreview()
        Haptics.keyTap()
    }

    private var labelText: Binding<String> {
        Binding(
            get: {
                guard let selectedLabelID,
                      let label = history.session.labels.first(where: { $0.id == selectedLabelID }) else {
                    return ""
                }
                return label.text
            },
            set: { newValue in
                if let id = selectedLabelID,
                   let index = history.session.labels.firstIndex(where: { $0.id == id }) {
                    let old = history.session.labels[index].text
                    guard old != newValue else { return }
                    history.recordContinuousChange(key: "labelText-\(id.uuidString)") { session in
                        guard let priorIndex = session.labels.firstIndex(where: { $0.id == id }) else { return }
                        session.labels[priorIndex].text = old
                    }
                    history.session.labels[index].text = newValue
                    history.session.labels[index].apply(drawingColor)
                    return
                }
                history.recordContinuousChange(key: "labelText-create") { _ in }
                var label = makeLabel(offset: history.session.labels.count)
                label.text = newValue
                label.apply(drawingColor)
                history.session.labels.append(label)
                selectedLabelID = label.id
            }
        )
    }

    private func addLabel() {
        if let selectedLabelID,
           let label = history.session.labels.first(where: { $0.id == selectedLabelID }),
           !label.isVisible {
            labelFieldFocused = true
            return
        }
        history.pushDiscrete()
        let label = makeLabel(offset: history.session.labels.count)
        history.session.labels.append(label)
        selectedLabelID = label.id
        labelFieldFocused = true
    }

    private func makeLabel(offset: Int) -> PhotoLabel {
        var label = PhotoLabel()
        label.apply(drawingColor)
        let step = 0.08 * CGFloat(offset)
        label.center = CGPoint(x: min(0.5 + step, 0.82), y: min(0.5 + step, 0.82))
        return label
    }

    private func nudgeLabel(_ id: UUID, dx: CGFloat, dy: CGFloat) {
        guard let index = history.session.labels.firstIndex(where: { $0.id == id }) else { return }
        selectedLabelID = id
        history.pushDiscrete()
        var center = history.session.labels[index].center
        center.x = clamp(center.x + dx, min: 0, max: 1)
        center.y = clamp(center.y + dy, min: 0, max: 1)
        history.session.labels[index].center = center
        history.discardUnchangedUndo()
    }

    private func labelFrame(_ label: PhotoLabel, in fitted: CGRect) -> CGRect {
        let textSize = label.isVisible
            ? PhotoLabelMetrics.textSize(text: label.text, in: fitted.size, scale: label.scale)
            : CGSize(width: 44, height: 28)
        let padding: CGFloat = 10
        let size = CGSize(width: max(textSize.width, 24) + padding * 2, height: max(textSize.height, 18) + padding * 2)
        let center = labelCenter(label, in: fitted)
        return CGRect(
            x: center.x - size.width / 2,
            y: center.y - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    private func labelCenter(_ label: PhotoLabel, in fitted: CGRect) -> CGPoint {
        CGPoint(
            x: fitted.minX + label.center.x * fitted.width,
            y: fitted.minY + label.center.y * fitted.height
        )
    }

    private func clampedLabelScale(_ scale: Double) -> Double {
        min(max(scale, PhotoLabel.minimumScale), PhotoLabel.maximumScale)
    }

    private func resizeLabel(_ id: UUID, by factor: Double) {
        guard let index = history.session.labels.firstIndex(where: { $0.id == id }) else { return }
        selectedLabelID = id
        history.pushDiscrete()
        history.session.labels[index].scale = clampedLabelScale(history.session.labels[index].scale * factor)
        history.discardUnchangedUndo()
    }

    private func labelDrag(_ id: UUID, fitted: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                guard mode == .text, labelGesture != .scale,
                      let index = history.session.labels.firstIndex(where: { $0.id == id }) else { return }
                selectedLabelID = id
                if labelGesture != .move {
                    history.pushDiscrete()
                    labelDragStart = history.session.labels[index].center
                    labelGesture = .move
                }
                guard let start = labelDragStart else { return }
                history.session.labels[index].center = CGPoint(
                    x: clamp(start.x + value.translation.width / max(fitted.width, 1), min: 0, max: 1),
                    y: clamp(start.y + value.translation.height / max(fitted.height, 1), min: 0, max: 1)
                )
            }
            .onEnded { _ in
                guard labelGesture == .move else { return }
                labelDragStart = nil
                labelGesture = nil
                history.discardUnchangedUndo()
            }
    }

    private func labelMagnify(_ id: UUID) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard mode == .text, labelGesture != .move,
                      let index = history.session.labels.firstIndex(where: { $0.id == id }) else { return }
                selectedLabelID = id
                if labelGesture != .scale {
                    history.pushDiscrete()
                    labelScaleStart = history.session.labels[index].scale
                    labelGesture = .scale
                }
                guard let start = labelScaleStart else { return }
                history.session.labels[index].scale = clampedLabelScale(start * Double(value.magnification))
            }
            .onEnded { _ in
                guard labelGesture == .scale else { return }
                labelScaleStart = nil
                labelGesture = nil
                history.discardUnchangedUndo()
            }
    }

    private func labelResize(_ id: UUID, fitted: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                guard mode == .text, labelGesture != .move,
                      let index = history.session.labels.firstIndex(where: { $0.id == id }) else { return }
                selectedLabelID = id
                let center = labelCenter(history.session.labels[index], in: fitted)
                let startDistance = max(
                    hypot(value.startLocation.x - center.x, value.startLocation.y - center.y),
                    1
                )
                let distance = max(hypot(value.location.x - center.x, value.location.y - center.y), 1)
                if labelGesture != .scale {
                    history.pushDiscrete()
                    labelScaleStart = history.session.labels[index].scale
                    labelGesture = .scale
                }
                guard let start = labelScaleStart else { return }
                history.session.labels[index].scale = clampedLabelScale(start * Double(distance / startDistance))
            }
            .onEnded { _ in
                guard labelGesture == .scale else { return }
                labelScaleStart = nil
                labelGesture = nil
                history.discardUnchangedUndo()
            }
    }

    private func redactionDrag(fitted: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                let point = normalizedPoint(value.location, in: fitted)
                if !isTracingRedaction {
                    history.pushDiscrete()
                    history.session.redactions.append(
                        RedactionStroke(
                            style: redactionStyle,
                            width: drawingWidth / max(fitted.width, 1),
                            points: [point]
                        )
                    )
                    isTracingRedaction = true
                } else if !history.session.redactions.isEmpty {
                    history.session.redactions[history.session.redactions.count - 1].points.append(point)
                }
            }
            .onEnded { _ in
                if let stroke = history.session.redactions.last, stroke.points.count < 2 {
                    history.session.redactions.removeLast()
                    history.discardUnchangedUndo()
                }
                isTracingRedaction = false
                invalidatePreview()
            }
    }

    private func normalizedPoint(_ location: CGPoint, in fitted: CGRect) -> CGPoint {
        CGPoint(
            x: clamp((location.x - fitted.minX) / max(fitted.width, 1), min: 0, max: 1),
            y: clamp((location.y - fitted.minY) / max(fitted.height, 1), min: 0, max: 1)
        )
    }

    private var currentImageSize: CGSize {
        if let previewImage, previewImage.size.width > 1, previewImage.size.height > 1 {
            return previewImage.size
        }
        guard let sourceImage else { return CGSize(width: 1, height: 1) }
        return history.session.orientedPixelSize(source: sourceImage.size)
    }

    private func invalidatePreview() {
        previewToken += 1
    }

    private func updatePreview() async {
        guard let sourceImage, let cgImage = sourceImage.cgImage else { return }
        let package = PhotoEditRenderer.package(
            source: cgImage,
            session: history.session,
            includeInk: mode != .draw,
            includeLabel: false,
            includeRedaction: true,
            includeCrop: false,
            maxPixel: Self.previewMaxPixel
        )
        guard let rendered = await PhotoEditRenderer.render(package) else { return }
        guard !Task.isCancelled else { return }
        previewImage = UIImage(cgImage: rendered)
    }

    private var saveChoiceDialog: some View {
        OptionsDialog(
            title: "Save this photo?",
            message: {
                Text(item.displayName)
            },
            options: [
                OptionsDialogOption(
                    title: "Save as New File",
                    subtitle: "Keep the original",
                    systemImage: "doc.on.doc",
                    action: saveAsNewFile
                ),
                OptionsDialogOption(
                    title: "Overwrite",
                    subtitle: "Replace this photo",
                    systemImage: "arrow.triangle.2.circlepath",
                    isDestructive: true,
                    action: overwritePhoto
                )
            ],
            onCancel: { showSaveChoice = false }
        )
    }

    private func presentSaveChoice() {
        showSaveChoice = true
    }

    private func saveAsNewFile() {
        showSaveChoice = false
        Task { await save(asNewFile: true) }
    }

    private func overwritePhoto() {
        showSaveChoice = false
        Task { await save(asNewFile: false) }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let data = try await store.decryptItemData(item)
            guard let image = UIImage(data: data) else {
                errorText = "Could not decode this image."
                return
            }
            sourceImage = image.normalizedUpOrientation()
            invalidatePreview()
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func save(asNewFile: Bool) async {
        guard sourceImage?.cgImage != nil else { return }
        isSaving = true
        errorText = nil
        defer { isSaving = false }

        do {
            guard let sourceImage, let cgImage = sourceImage.cgImage else { return }
            let package = PhotoEditRenderer.package(
                source: cgImage,
                session: history.session,
                includeInk: true,
                includeLabel: true,
                includeRedaction: true,
                includeCrop: true,
                maxPixel: nil
            )
            guard let rendered = await PhotoEditRenderer.render(package),
                  let jpeg = UIImage(cgImage: rendered).jpegData(compressionQuality: 0.92) else {
                throw SecurityError.encryptionFailed
            }
            let outcome: SaveOutcome
            if asNewFile {
                try await store.saveImageAsNewFile(jpeg, copying: item)
                outcome = .savedAsNew
            } else {
                try await store.replaceImageData(jpeg, for: item, displayName: item.displayName)
                outcome = .overwritten
            }
            Haptics.success()
            await onSaved(outcome)
            dismiss()
        } catch {
            Haptics.error()
            errorText = error.localizedDescription
        }
    }

    private func fittedImageRect(imageSize: CGSize, in container: CGSize) -> CGRect {
        let imageAspect = imageSize.width / max(imageSize.height, 1)
        let containerAspect = container.width / max(container.height, 1)
        if imageAspect > containerAspect {
            let width = container.width
            let height = width / imageAspect
            return CGRect(x: 0, y: (container.height - height) / 2, width: width, height: height)
        } else {
            let height = container.height
            let width = height * imageAspect
            return CGRect(x: (container.width - width) / 2, y: 0, width: width, height: height)
        }
    }

    private func clamp(_ value: CGFloat, min: CGFloat, max: CGFloat) -> CGFloat {
        Swift.min(Swift.max(value, min), max)
    }
}

private enum CropDragHandle {
    case move
    case corner(CropHandleCorner)
}

private extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat {
        hypot(x - other.x, y - other.y)
    }
}

private struct CropMask: Shape {
    let cropRect: CGRect

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addRect(cropRect)
        return path
    }
}

private struct CropRectangle: Shape {
    let cropRect: CGRect

    func path(in rect: CGRect) -> Path {
        Path(cropRect)
    }
}

extension UIImage {
    func normalizedUpOrientation() -> UIImage {
        guard imageOrientation != .up else { return self }
        guard size.width > 0, size.height > 0 else { return self }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// `@concurrent` keeps this bitmap work off the main actor. Pixels are rotated with
    /// Core Graphics so we never call `UIImage.draw` off the main actor (that deadlocks
    /// when the caller is waiting on MainActor) and never adopt the screen scale.
    /// Quarter turns swap pixel width and height exactly — transforming the rect and
    /// rounding with `integral` grew the bitmap by a pixel on every tap.
    @concurrent
    func rotated(by degrees: CGFloat) async -> UIImage {
        let quarterTurns = Int((degrees / 90).rounded())
        let turns = ((quarterTurns % 4) + 4) % 4
        guard turns != 0, let source = cgImage else { return self }

        let imageScale = scale
        let width = source.width
        let height = source.height
        guard width > 0, height > 0 else { return self }

        let swapAxes = turns % 2 == 1
        let newWidth = swapAxes ? height : width
        let newHeight = swapAxes ? width : height

        if Task.isCancelled { return self }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: newWidth,
            height: newHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return self }

        let radians = CGFloat(turns) * .pi / 2
        context.translateBy(x: CGFloat(newWidth) / 2, y: CGFloat(newHeight) / 2)
        context.rotate(by: radians)
        context.translateBy(x: -CGFloat(width) / 2, y: -CGFloat(height) / 2)
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))

        guard let rotated = context.makeImage() else { return self }
        return UIImage(cgImage: rotated, scale: imageScale, orientation: .up)
    }
}
