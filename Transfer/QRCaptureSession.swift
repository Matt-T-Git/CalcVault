import AVFoundation
import Foundation

/// Owns the QR capture session and the serial queue that drives it.
///
/// None of AVFoundation's capture types are `Sendable`, and there is no way
/// to say "this object is confined to one queue" in the type system. This
/// class *is* that confinement, and the rules are narrow enough to check by
/// reading this one file:
///
/// - The session is only ever mutated on `queue`.
/// - `makePreviewLayer()` runs on the main actor and only reads the
///   reference; the layer is attached before configuration begins, which is
///   the ordering Apple's own capture samples use.
/// - Scan results arrive on the main actor, because the metadata output is
///   given `.main` as its callback queue.
///
/// That is what makes the unchecked conformance a statement about this type
/// rather than a way to quiet the compiler.
final class QRCaptureSession: NSObject, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.filesafe.calc.qr-scanner")

    /// Invoked on the main actor, at most once per session.
    private let onScanned: (Data) -> Void

    /// Touched only on `queue`.
    private var isConfigured = false
    /// Touched only on `queue`. Desired run state, tracked separately from
    /// the session's actual state because `start()` can be requested before
    /// configuration has finished.
    private var wantsToRun = false
    /// Touched only on the main actor. A QR code is re-detected on every
    /// frame, so the first match has to latch.
    private var hasScanned = false

    init(onScanned: @escaping (Data) -> Void) {
        self.onScanned = onScanned
        super.init()
    }

    /// Builds the preview layer. Main-actor only, and it just captures the
    /// session reference for display; it never mutates it.
    @MainActor
    func makePreviewLayer() -> AVCaptureVideoPreviewLayer {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        return layer
    }

    /// Attaches the camera input and metadata output on the session queue.
    ///
    /// `startRunning()` blocks, and Apple documents that configuration and
    /// run control belong off the main thread, which is the whole reason
    /// this type exists.
    func configure() async throws {
        // Ask first, so a refused camera surfaces as a real error instead of
        // a preview that stays black forever.
        guard await Self.hasCameraAccess() else {
            throw SecurityError.cameraAccessDenied
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async { [self] in
                do {
                    try configureOnQueue()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Requests running. Safe to call before `configure()` has finished: the
    /// intent is recorded and applied once configuration lands.
    ///
    /// Ordering genuinely cannot be assumed here. `configure()` reaches the
    /// queue only after an `await`, while `start()` is called straight from
    /// `viewWillAppear`, so the start request usually arrives first.
    func start() {
        queue.async { [self] in
            wantsToRun = true
            applyRunStateOnQueue()
        }
    }

    func stop() {
        queue.async { [self] in
            wantsToRun = false
            applyRunStateOnQueue()
        }
    }

    private static func hasCameraAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            true
        case .notDetermined:
            await AVCaptureDevice.requestAccess(for: .video)
        default:
            false
        }
    }

    // MARK: - Queue-confined

    private func configureOnQueue() throws {
        guard !isConfigured else { return }

        let output = AVCaptureMetadataOutput()
        session.beginConfiguration()
        do {
            guard
                let device = AVCaptureDevice.default(for: .video),
                let input = try? AVCaptureDeviceInput(device: device),
                session.canAddInput(input),
                session.canAddOutput(output)
            else {
                session.commitConfiguration()
                throw SecurityError.cameraUnavailable
            }
            session.addInput(input)
            session.addOutput(output)
        }
        session.commitConfiguration()

        // Supported types are only valid once the output is attached, so this
        // has to follow `addOutput`.
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]
        isConfigured = true

        // A start request that arrived before configuration finished is
        // honoured here rather than being dropped.
        applyRunStateOnQueue()
    }

    private func applyRunStateOnQueue() {
        guard isConfigured else { return }
        if wantsToRun, !session.isRunning {
            session.startRunning()
        } else if !wantsToRun, session.isRunning {
            session.stopRunning()
        }
    }
}

extension QRCaptureSession: AVCaptureMetadataOutputObjectsDelegate {
    nonisolated func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        // Read the payload out here: the metadata objects are not Sendable,
        // so only the extracted `Data` crosses into the actor.
        guard
            let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
            let string = object.stringValue,
            let data = string.data(using: .utf8)
        else { return }

        // The delegate queue is `.main`, set in `configureOnQueue`, so this
        // genuinely is the main actor and the assumption is checkable.
        MainActor.assumeIsolated {
            guard !hasScanned else { return }
            hasScanned = true
            Haptics.success()
            onScanned(data)
        }
    }
}
