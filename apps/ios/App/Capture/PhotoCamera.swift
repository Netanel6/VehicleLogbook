import AVFoundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Native still capture. Callers own what happens to the image after capture.
struct PhotoCamera: UIViewControllerRepresentable {
    enum Availability {
        case ready, unavailable, permissionDenied
    }

    enum Result {
        case captured(UIImage), cancelled, failed
    }

    let finish: (Result) -> Void

    @MainActor
    static func requestAvailability() async -> Availability {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { return .unavailable }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return .ready
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .video) ? .ready : .permissionDenied
        case .denied, .restricted: return .permissionDenied
        @unknown default: return .unavailable
        }
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        if UIImagePickerController.isCameraDeviceAvailable(.rear) { controller.cameraDevice = .rear }
        controller.mediaTypes = [UTType.image.identifier]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let finish: (Result) -> Void

        init(finish: @escaping (Result) -> Void) { self.finish = finish }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(.cancelled) }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let image = info[.originalImage] as? UIImage else { finish(.failed); return }
            finish(.captured(image))
        }
    }
}
