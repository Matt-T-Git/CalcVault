import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// A photo or video taken with the device camera. The system camera writes to a private
/// temporary file and does not add the capture to Photos unless the app does so explicitly.
enum CameraCapture: Sendable {
    case photo(Data)
    case video(URL)
}

/// Wraps the system camera. The captured file is handed back to the vault; it is never saved
/// to the Photos library from this view.
struct CameraCaptureView: UIViewControllerRepresentable {
    var onCapture: (Result<CameraCapture, Error>) -> Void
    var onCancel: () -> Void

    static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onCapture: onCapture, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        picker.allowsEditing = false
        picker.videoQuality = .typeHigh
        picker.mediaTypes = Self.supportedMediaTypes
        if picker.mediaTypes.contains(UTType.image.identifier) {
            picker.cameraCaptureMode = .photo
        }
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    private static var supportedMediaTypes: [String] {
        let available = Set(UIImagePickerController.availableMediaTypes(for: .camera) ?? [])
        return [UTType.image.identifier, UTType.movie.identifier].filter(available.contains)
    }

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let onCapture: (Result<CameraCapture, Error>) -> Void
        let onCancel: () -> Void

        init(
            onCapture: @escaping (Result<CameraCapture, Error>) -> Void,
            onCancel: @escaping () -> Void
        ) {
            self.onCapture = onCapture
            self.onCancel = onCancel
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCancel()
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let videoURL = info[.mediaURL] as? URL {
                onCapture(.success(.video(videoURL)))
                return
            }

            guard let image = info[.originalImage] as? UIImage,
                  let data = image.jpegData(compressionQuality: 0.92) else {
                onCapture(.failure(SecurityError.invalidBlob))
                return
            }
            onCapture(.success(.photo(data)))
        }
    }
}
