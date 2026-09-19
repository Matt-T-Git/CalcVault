import SwiftUI
import AVFoundation

/// Camera view that reads the pairing code shown on the other iPhone.
struct QRScannerView: UIViewControllerRepresentable {
    let onScanned: (Data) -> Void
    let onFailure: (Error) -> Void

    func makeUIViewController(context: Context) -> QRScannerViewController {
        let controller = QRScannerViewController()
        controller.onScanned = onScanned
        controller.onFailure = onFailure
        return controller
    }

    func updateUIViewController(_ controller: QRScannerViewController, context: Context) {}
}

final class QRScannerViewController: UIViewController {
    var onScanned: ((Data) -> Void)?
    var onFailure: ((Error) -> Void)?

    /// `AVCaptureSession` is safe to start and stop off the main thread and
    /// Apple's own samples do exactly that, but it isn't `Sendable`. The
    /// dedicated serial queue below is what actually keeps this ordered.
    private nonisolated(unsafe) let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.filesafe.calc.qr-scanner")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    /// A QR code is re-detected on every frame; only the first one counts.
    private var hasScanned = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureSession()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let session = session
        sessionQueue.async {
            guard !session.isRunning else { return }
            session.startRunning()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let session = session
        sessionQueue.async {
            guard session.isRunning else { return }
            session.stopRunning()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    private func configureSession() {
        guard
            let device = AVCaptureDevice.default(for: .video),
            let input = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(input)
        else {
            onFailure?(SecurityError.cameraUnavailable)
            return
        }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            onFailure?(SecurityError.cameraUnavailable)
            return
        }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer
    }
}

// The metadata output is given `.main` as its callback queue, so these
// callbacks genuinely arrive on the main actor.
extension QRScannerViewController: @preconcurrency AVCaptureMetadataOutputObjectsDelegate {
    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard
            !hasScanned,
            let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
            let string = object.stringValue,
            let data = string.data(using: .utf8)
        else { return }

        hasScanned = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onScanned?(data)
    }
}
