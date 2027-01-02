import SwiftUI
import VisionKit

/// The camera, reading a book's ISBN barcode: an EAN-13 starting 978 or 979.
/// It reports the first one it sees, once.
struct ISBNScannerView: UIViewControllerRepresentable {
    let onScan: @MainActor (String) -> Void

    /// False on devices without the scanner, and when the camera is not allowed.
    @MainActor static var isAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    /// The ISBN in a barcode's text, or nil when it is not a book's.
    nonisolated static func isbn(in payload: String) -> String? {
        let code = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard code.count == 13, code.allSatisfy({ $0.isASCII && $0.isNumber }),
              code.hasPrefix("978") || code.hasPrefix("979") else { return nil }
        return code
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.onScan = onScan
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan)
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onScan: @MainActor (String) -> Void
        private var reported = false

        init(onScan: @escaping @MainActor (String) -> Void) {
            self.onScan = onScan
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            guard !reported else { return }
            for item in addedItems {
                guard case .barcode(let barcode) = item,
                      let payload = barcode.payloadStringValue,
                      let isbn = ISBNScannerView.isbn(in: payload) else { continue }
                reported = true
                dataScanner.stopScanning()
                onScan(isbn)
                return
            }
        }
    }
}
