import SwiftUI
import VisionKit

/// The camera barcode scanner (VisionKit). Calls `onScan` once with the first
/// barcode it reads, or `onFailure` once if the camera stops working.
/// Vision reports UPC-A as EAN-13 with a leading 0.
struct BarcodeScannerView: UIViewControllerRepresentable {
    let onScan: (String) -> Void
    let onFailure: () -> Void

    /// Whether this device can scan at all. Camera permission is checked separately.
    static var isSupported: Bool { DataScannerViewController.isSupported }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .upce])],
            qualityLevel: .balanced,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        // Once a scan or failure has ended the session, don't restart the camera
        // while the cover animates away.
        guard !context.coordinator.done, !scanner.isScanning else { return }
        do {
            try scanner.startScanning()
        } catch {
            context.coordinator.fail()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan, onFailure: onFailure) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onScan: (String) -> Void
        let onFailure: () -> Void
        private(set) var done = false

        init(onScan: @escaping (String) -> Void, onFailure: @escaping () -> Void) {
            self.onScan = onScan
            self.onFailure = onFailure
        }

        func fail() {
            guard !done else { return }
            done = true
            // Called during a view update, so change SwiftUI state afterwards.
            Task { onFailure() }
        }

        func dataScanner(_ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            fail()
        }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for case .barcode(let barcode) in items {
                if let payload = barcode.payloadStringValue, !payload.isEmpty {
                    done = true
                    scanner.stopScanning()
                    onScan(payload)
                    return
                }
            }
        }
    }
}
