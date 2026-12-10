import OSLog
import SwiftUI
import UIKit
import VisionKit

/// Reusable live-camera adapter: it reports visible text and bounds, not plate numbers.
struct LiveTextScanner: UIViewControllerRepresentable {
    struct Observation {
        let text: String
        let bounds: CGRect
    }

    let onUpdate: ([Observation]) -> Void
    let onUnavailable: () -> Void

    static var isSupported: Bool { DataScannerViewController.isSupported }

    func makeUIViewController(context: Context) -> Host {
        Host(onUpdate: onUpdate, onUnavailable: onUnavailable)
    }

    func updateUIViewController(_ host: Host, context: Context) {
        host.onUpdate = onUpdate
        host.onUnavailable = onUnavailable
    }

    @MainActor
    final class Host: UIViewController, DataScannerViewControllerDelegate {
        var onUpdate: ([Observation]) -> Void
        var onUnavailable: () -> Void
        private let scanner = DataScannerViewController(
            recognizedDataTypes: [.text()],
            qualityLevel: .balanced,
            recognizesMultipleItems: true,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: false,
            isHighlightingEnabled: false
        )
        private let guide = UIView()

        init(onUpdate: @escaping ([Observation]) -> Void, onUnavailable: @escaping () -> Void) {
            self.onUpdate = onUpdate
            self.onUnavailable = onUnavailable
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            addChild(scanner)
            scanner.view.frame = view.bounds
            scanner.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(scanner.view)
            scanner.didMove(toParent: self)
            scanner.delegate = self
            guide.layer.borderWidth = 2
            guide.layer.borderColor = UIColor.white.withAlphaComponent(0.9).cgColor
            guide.layer.cornerRadius = 12
            guide.isUserInteractionEnabled = false
            view.addSubview(guide)
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            let width = min(view.bounds.width * 0.86, 680)
            let height = min(max(width * 0.29, 92), view.bounds.height * 0.42)
            guard width > 0, height > 0 else { return }
            let rect = CGRect(x: (view.bounds.width - width) / 2,
                              y: (view.bounds.height - height) / 2,
                              width: width, height: height)
            guide.frame = rect
            scanner.regionOfInterest = view.convert(rect, to: scanner.view)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard !scanner.isScanning else { return }
            do {
                try scanner.startScanning()
                PlateScanLog.logger.debug("Live text scanning started")
            } catch {
                PlateScanLog.logger.error("Live text scanning failed to start: \(String(describing: error), privacy: .public)")
                onUnavailable()
            }
        }

        override func viewDidDisappear(_ animated: Bool) {
            scanner.stopScanning()
            onUpdate([])
            super.viewDidDisappear(animated)
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) { publish(allItems) }

        func dataScanner(_ dataScanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) { publish(allItems) }

        func dataScanner(_ dataScanner: DataScannerViewController, didRemove removedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) { publish(allItems) }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            PlateScanLog.logger.error("Live text scanning became unavailable: \(String(describing: error), privacy: .public)")
            onUnavailable()
        }

        private func publish(_ items: [RecognizedItem]) {
            onUpdate(items.compactMap { item in
                guard case .text(let text) = item else { return nil }
                let b = text.bounds
                let xs = [b.topLeft.x, b.topRight.x, b.bottomRight.x, b.bottomLeft.x]
                let ys = [b.topLeft.y, b.topRight.y, b.bottomRight.y, b.bottomLeft.y]
                guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max()
                else { return nil }
                return .init(text: text.transcript, bounds: CGRect(x: left, y: top,
                                                                    width: right - left, height: bottom - top))
            })
        }
    }
}

/// Local diagnostics for plate scanning. Transcripts stay private outside an attached debugger.
enum PlateScanLog {
    static let logger = Logger(subsystem: "com.netanelamar.vehiclelogbook", category: "PlateScan")
}
