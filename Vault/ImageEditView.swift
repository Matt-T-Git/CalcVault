import SwiftUI
import PencilKit
import UIKit

/// Crop, rotate, and draw on an encrypted vault photo, then overwrite it or save a new photo.
struct ImageEditView: View {
    enum SaveOutcome: Sendable {
        case overwritten
        case savedAsNew
    }

    enum EditMode: String, CaseIterable, Identifiable {
        case crop = "Crop"
        case draw = "Draw"

        var id: String { rawValue }
    }

    enum AspectPreset: String, CaseIterable, Identifiable {
        case free = "Free"
        case square = "1:1"
        case fourThree = "4:3"
        case sixteenNine = "16:9"

        var id: String { rawValue }

        var ratio: CGFloat? {
            switch self {
            case .free: nil
            case .square: 1
            case .fourThree: 4 / 3
            case .sixteenNine: 16 / 9
            }
        }
    }

    @Environment(AppSession.self) private var session
    @Environment(\.calcTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Smallest fraction of the image either crop dimension may shrink to.
    private static let minimumCropSize: CGFloat = 0.05
    /// How close a drag has to start to a corner to resize rather than move the crop.
    private static let handleGrabRadius: CGFloat = 32

    let item: VaultItem
    let store: VaultStore
    var onSaved: (SaveOutcome) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var sourceImage: UIImage?
    @State private var workingImage: UIImage?
    @State private var mode: EditMode = .crop
    @State private var cropNormalized = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
    @State private var aspect: AspectPreset = .free
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var isRotating = false
    @State private var pendingRotationDegrees: CGFloat = 0
    @State private var rotationGeneration = 0
    @State private var errorText: String?
    @State private var showSaveChoice = false
    @State private var dragStartCrop: CGRect?
    @State private var activeHandle: CropDragHandle?

    @State private var drawing = PKDrawing()
    @State private var canvasSize: CGSize = .zero
    @State private var drawingTool: DrawingToolKind = .pen
    @State private var drawingColor: Color = .orange
    @State private var drawingWidth: CGFloat = 8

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
                } else if let image = workingImage {
                    VStack(spacing: 14) {
                        Picker("Mode", selection: $mode) {
                            ForEach(EditMode.allCases) { editMode in
                                Text(editMode.rawValue).tag(editMode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 16)
                        .onChange(of: mode) { oldValue, newValue in
                            if oldValue == .draw, newValue == .crop {
                                commitDrawingIntoWorkingImage()
                            }
                        }

                        Group {
                            if mode == .crop {
                                cropCanvas(image)
                            } else {
                                drawCanvas(image)
                            }
                        }
                        .padding(.horizontal, 16)

                        if mode == .crop {
                            aspectPicker
                            cropTools
                        } else {
                            DrawingToolbar(
                                tool: $drawingTool,
                                color: $drawingColor,
                                lineWidth: $drawingWidth
                            )
                            drawTools
                        }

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
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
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
                    .disabled(workingImage == nil || isSaving || isRotating)
                    .accessibilityLabel("Save")
                    .accessibilityValue(isSaving ? "Saving" : "")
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
        .task(id: rotationGeneration) {
            guard rotationGeneration > 0 else { return }
            await drainPendingRotations()
        }
        .protectFromScreenCapture(enabled: session.screenCaptureProtectionEnabled)
    }

    private var aspectPicker: some View {
        Picker("Aspect", selection: $aspect) {
            ForEach(AspectPreset.allCases) { preset in
                Text(preset.rawValue).tag(preset)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .onChange(of: aspect) { _, newValue in
            applyAspect(newValue)
        }
    }

    private var cropTools: some View {
        HStack(spacing: 18) {
            editButton("Rotate left", systemImage: "rotate.left") {
                rotate(-90)
            }
            editButton("Rotate right", systemImage: "rotate.right") {
                rotate(90)
            }
            editButton("Reset", systemImage: "arrow.counterclockwise") {
                resetCrop()
                workingImage = sourceImage
                drawing = PKDrawing()
            }
            .disabled(isRotating || isSaving)
            .opacity(isRotating || isSaving ? 0.45 : 1)
        }
        .padding(.horizontal, 16)
    }

    private var drawTools: some View {
        HStack(spacing: 18) {
            editButton("Clear ink", systemImage: "eraser") {
                guard !drawing.strokes.isEmpty else { return }
                drawing = PKDrawing()
                Haptics.keyTap()
            }
            .disabled(drawing.strokes.isEmpty)
            .opacity(drawing.strokes.isEmpty ? 0.45 : 1)

            editButton("Undo stroke", systemImage: "arrow.uturn.backward") {
                undoLastStroke()
            }
            .disabled(drawing.strokes.isEmpty)
            .opacity(drawing.strokes.isEmpty ? 0.45 : 1)
        }
        .padding(.horizontal, 16)
    }

    private func editButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                Text(title)
                    .font(.callout)
            }
            .foregroundStyle(theme.primaryText)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.vaultCard))
        }
        .buttonStyle(.plain)
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityIdentifier("imageEdit.\(title.lowercased().replacingOccurrences(of: " ", with: "_"))")
    }

    private func cropCanvas(_ image: UIImage) -> some View {
        GeometryReader { geo in
            let fitted = fittedImageRect(imageSize: image.size, in: geo.size)
            ZStack {
                Color.black.opacity(0.35)

                ProtectedImageView(image: image, contentMode: .scaleAspectFit)
                    .frame(width: fitted.width, height: fitted.height)
                    .position(x: fitted.midX, y: fitted.midY)

                CropMask(cropRect: cropRect(in: fitted))
                    .fill(style: FillStyle(eoFill: true))
                    .foregroundStyle(.black.opacity(0.55))
                    .allowsHitTesting(false)

                CropRectangle(cropRect: cropRect(in: fitted))
                    .stroke(theme.vaultAccent, lineWidth: 2)

                // The handles are purely visual. Dragging is owned by the canvas below, because a
                // gesture attached to a handle would measure its translation in a coordinate
                // space that moves with the handle, feeding its own movement back in.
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
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .accessibilityAction(named: "Move crop up") { moveCrop(dx: 0, dy: -0.02) }
            .accessibilityAction(named: "Move crop down") { moveCrop(dx: 0, dy: 0.02) }
            .accessibilityAction(named: "Move crop left") { moveCrop(dx: -0.02, dy: 0) }
            .accessibilityAction(named: "Move crop right") { moveCrop(dx: 0.02, dy: 0) }
        }
        .frame(maxHeight: .infinity)
    }

    private func drawCanvas(_ image: UIImage) -> some View {
        GeometryReader { geo in
            let fitted = fittedImageRect(imageSize: image.size, in: geo.size)
            ZStack {
                Color.black.opacity(0.35)

                ZStack {
                    ProtectedImageView(image: image, contentMode: .scaleAspectFit)

                    DrawingCanvasView(
                        drawing: $drawing,
                        tool: drawingTool.tool(color: drawingColor, width: drawingWidth),
                        isEnabled: true
                    )
                }
                .frame(width: fitted.width, height: fitted.height)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .position(x: fitted.midX, y: fitted.midY)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .onAppear { canvasSize = fitted.size }
            .onChange(of: fitted.size) { _, newValue in canvasSize = newValue }
        }
        .frame(maxHeight: .infinity)
    }

    private func undoLastStroke() {
        guard !drawing.strokes.isEmpty else { return }
        var next = drawing
        next.strokes.removeLast()
        drawing = next
        Haptics.keyTap()
    }

    private func commitDrawingIntoWorkingImage() {
        guard let base = workingImage, !drawing.strokes.isEmpty else { return }
        guard canvasSize.width > 1, canvasSize.height > 1 else { return }

        // Render the ink at the base image's native resolution so quality survives the merge.
        let renderScale = base.size.width / canvasSize.width
        let overlay = drawing.image(
            from: CGRect(origin: .zero, size: canvasSize),
            scale: renderScale
        )

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = base.scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: base.size, format: format)
        let merged = renderer.image { _ in
            let bounds = CGRect(origin: .zero, size: base.size)
            base.draw(in: bounds)
            overlay.draw(in: bounds)
        }
        workingImage = merged
        drawing = PKDrawing()
    }

    private func cropRect(in fitted: CGRect) -> CGRect {
        CGRect(
            x: fitted.minX + cropNormalized.minX * fitted.width,
            y: fitted.minY + cropNormalized.minY * fitted.height,
            width: cropNormalized.width * fitted.width,
            height: cropNormalized.height * fitted.height
        )
    }

    /// One gesture for both moving and resizing. Which of the two a drag performs is decided once,
    /// from where it began, so the crop cannot change hands part-way through.
    private func cropDrag(fitted: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if dragStartCrop == nil {
                    dragStartCrop = cropNormalized
                    activeHandle = handle(grabbedAt: value.startLocation, in: cropRect(in: fitted))
                }
                guard let start = dragStartCrop, let activeHandle else { return }

                let dx = value.translation.width / fitted.width
                let dy = value.translation.height / fitted.height

                switch activeHandle {
                case .corner(let corner):
                    cropNormalized = resizedCrop(from: start, corner: corner, dx: dx, dy: dy)
                case .move:
                    var next = start
                    next.origin.x = clamp(start.origin.x + dx, min: 0, max: 1 - start.width)
                    next.origin.y = clamp(start.origin.y + dy, min: 0, max: 1 - start.height)
                    cropNormalized = next
                }
            }
            .onEnded { _ in
                dragStartCrop = nil
                activeHandle = nil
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

    private func resizedCrop(from start: CGRect, corner: CropHandleCorner, dx: CGFloat, dy: CGFloat) -> CGRect {
        let minimum = Self.minimumCropSize
        var left = start.minX
        var top = start.minY
        var right = start.maxX
        var bottom = start.maxY

        // Each dragged edge is clamped against the edge opposite it, so the anchored corner
        // stays put instead of being pushed along once the crop reaches its minimum.
        switch corner {
        case .topLeft:
            left = clamp(left + dx, min: 0, max: right - minimum)
            top = clamp(top + dy, min: 0, max: bottom - minimum)
        case .topRight:
            right = clamp(right + dx, min: left + minimum, max: 1)
            top = clamp(top + dy, min: 0, max: bottom - minimum)
        case .bottomLeft:
            left = clamp(left + dx, min: 0, max: right - minimum)
            bottom = clamp(bottom + dy, min: top + minimum, max: 1)
        case .bottomRight:
            right = clamp(right + dx, min: left + minimum, max: 1)
            bottom = clamp(bottom + dy, min: top + minimum, max: 1)
        }

        var rect = CGRect(x: left, y: top, width: right - left, height: bottom - top)
        if let ratio = normalizedRatio(for: aspect) {
            rect = forceAspect(rect, ratio: ratio, anchored: corner)
        }
        return rect
    }

    /// Presets describe a shape in pixels, but the crop rect is normalized to the image's own
    /// bounds — so the ratio has to be divided by the image's aspect to survive the conversion.
    /// Without this, 1:1 on a landscape photo produces a landscape crop.
    private func normalizedRatio(for preset: AspectPreset) -> CGFloat? {
        guard let ratio = preset.ratio,
              let size = workingImage?.size,
              size.width > 0,
              size.height > 0 else { return nil }
        return ratio * size.height / size.width
    }

    private func forceAspect(_ rect: CGRect, ratio: CGFloat, anchored: CropHandleCorner) -> CGRect {
        var width = rect.width
        var height = width / ratio
        if height > rect.height {
            height = rect.height
            width = height * ratio
        }

        var x = rect.minX
        var y = rect.minY
        switch anchored {
        case .topLeft:
            x = rect.maxX - width
            y = rect.maxY - height
        case .topRight:
            y = rect.maxY - height
        case .bottomLeft:
            x = rect.maxX - width
        case .bottomRight:
            break
        }

        x = clamp(x, min: 0, max: 1 - width)
        y = clamp(y, min: 0, max: 1 - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Snapping to a preset fits the largest rect of that shape inside the image, centred on the
    /// current crop. Deriving the new size from the old one instead only ever shrinks it, so
    /// switching between presets used to collapse the crop a little further each time.
    private func applyAspect(_ preset: AspectPreset) {
        guard let ratio = normalizedRatio(for: preset) else { return }
        let center = CGPoint(x: cropNormalized.midX, y: cropNormalized.midY)

        var width: CGFloat = 1
        var height = width / ratio
        if height > 1 {
            height = 1
            width = height * ratio
        }

        let x = clamp(center.x - width / 2, min: 0, max: 1 - width)
        let y = clamp(center.y - height / 2, min: 0, max: 1 - height)
        cropNormalized = CGRect(x: x, y: y, width: width, height: height)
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
        cropNormalized = resizedCrop(from: cropNormalized, corner: corner, dx: horizontal, dy: vertical)
    }

    private func moveCrop(dx: CGFloat, dy: CGFloat) {
        cropNormalized.origin.x = clamp(
            cropNormalized.origin.x + dx,
            min: 0,
            max: 1 - cropNormalized.width
        )
        cropNormalized.origin.y = clamp(
            cropNormalized.origin.y + dy,
            min: 0,
            max: 1 - cropNormalized.height
        )
    }

    private func resetCrop() {
        aspect = .free
        cropNormalized = CGRect(x: 0.05, y: 0.05, width: 0.9, height: 0.9)
    }

    private func rotate(_ degrees: CGFloat) {
        pendingRotationDegrees += degrees
        if !isRotating {
            rotationGeneration += 1
        }
    }

    /// Applies queued 90° taps as they arrive so a double-tap becomes 180° instead of
    /// overlapping two bitmap renders of the same photo.
    private func drainPendingRotations() async {
        guard !isRotating else { return }
        isRotating = true
        defer { isRotating = false }

        if mode == .draw {
            commitDrawingIntoWorkingImage()
        }

        var didRotate = false
        while pendingRotationDegrees != 0 {
            guard let image = workingImage else {
                pendingRotationDegrees = 0
                return
            }
            let degrees = pendingRotationDegrees
            pendingRotationDegrees = 0
            let rotated = await image.rotated(by: degrees)
            if Task.isCancelled { return }
            workingImage = rotated
            resetCrop()
            didRotate = true
        }
        if didRotate {
            Haptics.keyTap()
        }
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
            workingImage = sourceImage
            resetCrop()
            drawing = PKDrawing()
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func save(asNewFile: Bool) async {
        guard workingImage != nil else { return }
        isSaving = true
        errorText = nil
        defer { isSaving = false }

        do {
            if mode == .draw {
                commitDrawingIntoWorkingImage()
            }
            guard let image = workingImage else { return }
            let cropped = try croppedImage(from: image, normalizedCrop: cropNormalized)
            guard let jpeg = cropped.jpegData(compressionQuality: 0.92) else {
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

    private func croppedImage(from image: UIImage, normalizedCrop: CGRect) throws -> UIImage {
        guard let cgImage = image.cgImage else { throw SecurityError.invalidBlob }
        let pixelRect = CGRect(
            x: normalizedCrop.minX * CGFloat(cgImage.width),
            y: normalizedCrop.minY * CGFloat(cgImage.height),
            width: normalizedCrop.width * CGFloat(cgImage.width),
            height: normalizedCrop.height * CGFloat(cgImage.height)
        ).integral

        guard pixelRect.width > 1, pixelRect.height > 1,
              let cropped = cgImage.cropping(to: pixelRect) else {
            throw SecurityError.invalidBlob
        }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: .up)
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

private enum CropHandleCorner: CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight

    var id: Self { self }

    var title: String {
        switch self {
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        }
    }

    func point(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft: CGPoint(x: rect.minX, y: rect.minY)
        case .topRight: CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomLeft: CGPoint(x: rect.minX, y: rect.maxY)
        case .bottomRight: CGPoint(x: rect.maxX, y: rect.maxY)
        }
    }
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
