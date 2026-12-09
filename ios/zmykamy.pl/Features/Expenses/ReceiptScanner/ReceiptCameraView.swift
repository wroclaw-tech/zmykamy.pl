import AVFoundation
import SwiftUI
import VisionKit

/// Takes photos with, and switches the torch of, the live receipt scanner.
@Observable
final class ReceiptCamera {
    nonisolated enum CaptureError: Error {
        case unavailable
    }

    @ObservationIgnored fileprivate weak var scanner: DataScannerViewController?
    fileprivate(set) var recognizedTextCount = 0
    private(set) var isTorchOn = false

    /// Enough recognized text to be a receipt rather than a stray label.
    var seesReceipt: Bool {
        recognizedTextCount >= 4
    }

    func capturePhoto() async throws -> UIImage {
        guard let scanner, scanner.isScanning else { throw CaptureError.unavailable }
        return try await scanner.capturePhoto()
    }

    func setTorch(on: Bool) {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch, device.isTorchAvailable else { return }
        do {
            try device.lockForConfiguration()
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
            isTorchOn = on
        } catch {
            isTorchOn = false
        }
    }
}

/// Live camera preview that highlights the text it recognizes, so it's clear the receipt is readable.
struct ReceiptCameraView: UIViewControllerRepresentable {
    let camera: ReceiptCamera
    let isScanning: Bool
    let onUnavailable: () -> Void

    /// False on the simulator, on devices without a supported camera, or when camera access is restricted.
    static var isAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.text()],
            qualityLevel: .accurate,
            recognizesMultipleItems: true,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        camera.scanner = scanner
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.onUnavailable = onUnavailable
        if isScanning, !context.coordinator.hasFailed, !scanner.isScanning {
            do {
                try scanner.startScanning()
            } catch {
                context.coordinator.reportUnavailable()
            }
        } else if !isScanning, scanner.isScanning {
            scanner.stopScanning()
        }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        coordinator.isDismantled = true
        coordinator.camera.setTorch(on: false)
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(camera: camera, onUnavailable: onUnavailable)
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let camera: ReceiptCamera
        var onUnavailable: () -> Void
        private(set) var hasFailed = false
        var isDismantled = false

        init(camera: ReceiptCamera, onUnavailable: @escaping () -> Void) {
            self.camera = camera
            self.onUnavailable = onUnavailable
        }

        func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            reportUnavailable()
        }

        func reportUnavailable() {
            guard !hasFailed, !isDismantled else { return }
            hasFailed = true
            // Startup can fail during a SwiftUI update; publish the error after that update finishes.
            Task { @MainActor [weak self] in
                guard let self, !isDismantled else { return }
                onUnavailable()
            }
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            camera.recognizedTextCount = allItems.count
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didRemove removedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            camera.recognizedTextCount = allItems.count
        }
    }
}
