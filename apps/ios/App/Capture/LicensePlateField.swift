import OSLog
import StarterCore
import SwiftUI
import UIKit

/// Both forms use the same live scanner and keep their existing manual field and save action.
struct LicensePlateField<Field: Hashable>: View {
    @Binding var plate: String
    let focus: FocusState<Field?>.Binding
    let field: Field
    @State private var showingScanner = false
    @State private var focusAfterScan = false

    var body: some View {
        VehicleField(title: "מספר לוחית רישוי") {
            HStack(spacing: 8) {
                TextField("מספר לוחית רישוי", text: $plate)
                    .keyboardType(.numberPad)
                    .focused(focus, equals: field)
                    .accessibilityIdentifier("license-plate-input")
                Button {
                    focus.wrappedValue = nil
                    showingScanner = true
                } label: {
                    Image(systemName: "camera")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("סריקת לוחית רישוי")
                .accessibilityHint("פותח מצלמה וממלא את המספר אוטומטית")
                .accessibilityIdentifier("license-plate-camera")
            }
        }
        .fullScreenCover(isPresented: $showingScanner, onDismiss: {
            guard focusAfterScan else { return }
            focusAfterScan = false
            focus.wrappedValue = field
        }) {
            LicensePlateScanView { number in
                if let number { plate = number }
                focusAfterScan = true
                showingScanner = false
            }
            .environment(\.layoutDirection, .rightToLeft)
        }
    }
}

private struct LicensePlateScanView: View {
    private enum Availability {
        case checking, ready, unavailable, denied
    }

    let finish: (String?) -> Void
    @Environment(\.openURL) private var openURL
    @State private var availability: Availability = .checking
    @State private var candidate: String?
    @State private var finished = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()
            if availability == .ready {
                LiveTextScanner(
                    onUpdate: { observations in
                        guard !finished else { return }
                        let next = LicensePlate.suggestion(from: observations.map {
                            .init(text: $0.text, bounds: $0.bounds)
                        })
                        if !observations.isEmpty {
                            let texts = observations.map { observation in
                                // Show non-ASCII marks as code points so look-alike separators are visible.
                                observation.text.unicodeScalars.map {
                                    $0.isASCII ? String($0) : String(format: "<U+%04X>", $0.value)
                                }.joined()
                            }.joined(separator: " | ")
                            PlateScanLog.logger.debug("OCR: \(texts) -> \(next ?? "no candidate")")
                        }
                        if next != candidate { candidate = next }
                    },
                    onUnavailable: {
                        candidate = nil
                        availability = .unavailable
                    }
                )
                .ignoresSafeArea()
                .accessibilityHidden(true)
            }
            VStack(spacing: 12) {
                switch availability {
                case .checking:
                    ProgressView("פותח מצלמה…").tint(.white)
                case .ready:
                    Text("מקם לוחית אחת בתוך המסגרת")
                        .accessibilityAddTraits(.isHeader)
                case .unavailable:
                    Text("סריקה חיה אינה זמינה. אפשר להקליד את המספר.")
                case .denied:
                    Text("אין גישה למצלמה. אפשר לאפשר גישה בהגדרות או להקליד.")
                    Button("פתיחת הגדרות") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(.bordered)
                }
                Button("הקלדה ידנית") { complete(nil) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("license-plate-manual")
            }
            .font(.callout.weight(.semibold))
            .foregroundStyle(.white)
            .tint(.white)
            .multilineTextAlignment(.center)
            .padding(16)
            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 16))
            .padding()
        }
        .task {
            guard LiveTextScanner.isSupported else {
                PlateScanLog.logger.error("DataScannerViewController is not supported on this device")
                availability = .unavailable
                return
            }
            let camera = await PhotoCamera.requestAvailability()
            guard !Task.isCancelled, !finished else { return }
            PlateScanLog.logger.debug("Camera availability: \(String(describing: camera), privacy: .public)")
            switch camera {
            case .ready: availability = .ready
            case .unavailable: availability = .unavailable
            case .permissionDenied: availability = .denied
            }
        }
        .task(id: candidate) {
            guard let number = candidate else { return }
            // Let transient or conflicting OCR settle without waiting for a tap or a still photo.
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard !Task.isCancelled, availability == .ready, candidate == number else { return }
            complete(number)
        }
    }

    private func complete(_ number: String?) {
        guard !finished else { return }
        PlateScanLog.logger.debug("Scan finished with \(number == nil ? "manual entry" : "a plate", privacy: .public)")
        finished = true
        finish(number)
    }
}
