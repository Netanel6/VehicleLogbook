import AVFoundation
import ImageIO
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Capture and preview only; photos stay in memory until the parent saves a treatment.
struct ServicePhotoCapture: View {
    @Binding var photos: [ServicePhotoSide: Data]
    @Binding var requestInProgress: Bool
    let controlsDisabled: Bool

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL
    @State private var camera: Selection?
    @State private var preview: Selection?
    @State private var chooseInput = false
    @State private var usePhotoLibrary = false
    @State private var libraryItem: PhotosPickerItem?
    @State private var librarySide: ServicePhotoSide?
    @State private var inputSide: ServicePhotoSide?
    @State private var retakeSide: ServicePhotoSide?
    @State private var permissionDenied = false
    @State private var captureError: String?

    private struct Selection: Identifiable {
        let side: ServicePhotoSide
        var id: String { side.rawValue }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10), count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("תמונות הרכב (לא חובה)").font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                Text("\(photos.count) / 4")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(photos.count) מתוך 4 תמונות")
            }
            Text("בחר צד כדי לצלם.")
                .font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach([ServicePhotoSide.front, .right, .left, .rear], id: \.self) { side in
                    tile(side)
                }
            }
            if requestInProgress { ProgressView("מכין תמונה…").font(.footnote) }
            if let captureError {
                Label(captureError, systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .fullScreenCover(item: $camera) { selection in
            TreatmentCameraController { result in
                camera = nil
                switch result {
                case .captured(let jpeg): photos[selection.side] = jpeg
                case .cancelled: break
                case .failed: captureError = "לא ניתן להכין את התמונה. אפשר לצלם שוב או להמשיך בלעדיה."
                }
            }
            .ignoresSafeArea()
        }
        .sheet(item: $preview, onDismiss: {
            guard let side = retakeSide else { return }
            retakeSide = nil
            openCamera(for: side)
        }) { selection in
            photoPreview(selection.side)
        }
        .confirmationDialog("המצלמה לא זמינה", isPresented: $chooseInput, titleVisibility: .visible) {
            Button("בחירה מהתמונות") {
                librarySide = inputSide
                libraryItem = nil
                usePhotoLibrary = true
            }
            if permissionDenied {
                Button("פתיחת הגדרות האפליקציה") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
            Button("ביטול", role: .cancel) {}
        } message: {
            Text(permissionDenied
                 ? "אפשר לאפשר גישה למצלמה בהגדרות או לבחור תמונה קיימת."
                 : "אפשר לבחור תמונה קיימת או להמשיך בלי לצרף תמונה.")
        }
        .photosPicker(isPresented: $usePhotoLibrary, selection: $libraryItem, matching: .images)
        .onChange(of: libraryItem) { _, item in
            guard let item, let side = librarySide else { return }
            requestInProgress = true
            captureError = nil
            Task {
                defer { requestInProgress = false }
                do {
                    guard let source = try await item.loadTransferable(type: Data.self),
                          let jpeg = TreatmentPhotoJPEG.make(from: source) else {
                        captureError = "לא ניתן לקרוא את התמונה שבחרת. אפשר לבחור תמונה אחרת."
                        return
                    }
                    photos[side] = jpeg
                } catch {
                    captureError = "לא ניתן לקרוא את התמונה שבחרת. אפשר לבחור תמונה אחרת."
                }
            }
        }
    }

    private func tile(_ side: ServicePhotoSide) -> some View {
        let image = photos[side].flatMap(UIImage.init(data:))
        return Button {
            if image != nil {
                preview = Selection(side: side)
            } else {
                openCamera(for: side)
            }
        } label: {
            VStack(spacing: 5) {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 48)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "camera")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 32, height: 32)
                        .background(VehicleTheme.blue.opacity(0.11), in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityHidden(true)
                }
                Text(side.captureTitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 63)
            .padding(8)
            .background(VehicleTheme.canvas, in: RoundedRectangle(cornerRadius: 13))
            .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(VehicleTheme.outline) }
            .overlay(alignment: .topTrailing) {
                if image != nil {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.green)
                        .background(VehicleTheme.surface, in: Circle())
                        .padding(5)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain)
        .disabled(controlsDisabled || requestInProgress)
        .accessibilityLabel(side.captureTitle)
        .accessibilityHint(image == nil ? "פתיחת מצלמה" : "תצוגה מקדימה, צילום מחדש או הסרה")
        .accessibilityIdentifier("service-photo-\(side.rawValue)")
    }

    private func photoPreview(_ side: ServicePhotoSide) -> some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let data = photos[side], let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .accessibilityLabel("תמונה: \(side.captureTitle)")
                    }
                    Button {
                        retakeSide = side
                        preview = nil
                    } label: {
                        Label("צילום מחדש", systemImage: "camera")
                    }
                    .buttonStyle(.borderedProminent)
                    Button(role: .destructive) {
                        photos.removeValue(forKey: side)
                        preview = nil
                    } label: {
                        Label("הסרת תמונה", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                }
                .padding()
                .frame(maxWidth: .infinity)
            }
            .background(VehicleTheme.canvas.ignoresSafeArea())
            .tint(VehicleTheme.blue)
            .navigationTitle(side.captureTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("סגור") { preview = nil }
                }
            }
            .environment(\.layoutDirection, .rightToLeft)
        }
    }

    private func openCamera(for side: ServicePhotoSide) {
        guard !controlsDisabled, !requestInProgress else { return }
        captureError = nil
        inputSide = side
        permissionDenied = false
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            chooseInput = true
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            camera = Selection(side: side)
        case .notDetermined:
            requestInProgress = true
            Task {
                let authorized = await AVCaptureDevice.requestAccess(for: .video)
                requestInProgress = false
                if authorized {
                    camera = Selection(side: side)
                } else {
                    permissionDenied = true
                    chooseInput = true
                }
            }
        case .denied, .restricted:
            permissionDenied = true
            chooseInput = true
        @unknown default:
            chooseInput = true
        }
    }
}

extension ServicePhotoSide {
    var captureTitle: String {
        switch self {
        case .front: "קדמי"
        case .right: "צד ימין"
        case .left: "צד שמאל"
        case .rear: "אחורי"
        }
    }
}

private struct TreatmentCameraController: UIViewControllerRepresentable {
    enum Result {
        case captured(Data), cancelled, failed
    }

    let finish: (Result) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        if UIImagePickerController.isCameraDeviceAvailable(.rear) {
            controller.cameraDevice = .rear
        }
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
            guard let image = info[.originalImage] as? UIImage,
                  let jpeg = TreatmentPhotoJPEG.make(from: image) else {
                finish(.failed)
                return
            }
            finish(.captured(jpeg))
        }
    }
}

private enum TreatmentPhotoJPEG {
    private static let dimension: CGFloat = 1_600
    private static let maxBytes = 8 * 1024 * 1024

    static func make(from source: Data) -> Data? {
        guard let imageSource = CGImageSourceCreateWithData(source as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(dimension),
              ] as CFDictionary) else { return nil }
        return make(from: UIImage(cgImage: image))
    }

    static func make(from image: UIImage) -> Data? {
        let longSide = max(image.size.width, image.size.height)
        guard longSide > 0, longSide.isFinite else { return nil }
        let scale = min(1, dimension / longSide)
        let size = CGSize(width: max(1, (image.size.width * scale).rounded()),
                          height: max(1, (image.size.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let data = rendered.jpegData(compressionQuality: 0.78), data.count <= maxBytes else { return nil }
        return data
    }
}
