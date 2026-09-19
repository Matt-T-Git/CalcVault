import SwiftUI
import AVFoundation

/// Camera view that reads the pairing code shown on the other iPhone.
struct QRScannerView: UIViewControllerRepresentable {
    let onScanned: (Data) -> Void
    let onFailure: (Error) -> Void

    func makeUIViewController(context: Context) -> QRScannerViewController {
        let controller = QRScannerViewController(onScanned: onScanned)
        controller.onFailure = onFailure
        return controller
    }

    func updateUIViewController(_ controller: QRScannerViewController, context: Context) {}
}

final class QRScannerViewController: UIViewController {
    var onFailure: ((Error) -> Void)?

    /// All capture-session work lives behind this type, which documents the
    /// queue confinement that makes it safe.
    private let capture: QRCaptureSession
    private var previewLayer: AVCaptureVideoPreviewLayer?

    init(onScanned: @escaping (Data) -> Void) {
        capture = QRCaptureSession(onScanned: onScanned)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("QRScannerViewController is created in code only")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        // Attach the preview before configuring, so the layer is already
        // holding the session when inputs arrive on the session queue.
        let layer = capture.makePreviewLayer()
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer

        Task {
            do {
                try await capture.configure()
            } catch {
                onFailure?(error)
            }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        capture.start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        capture.stop()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }
}
