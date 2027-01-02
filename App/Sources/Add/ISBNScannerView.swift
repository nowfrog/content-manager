import AVFoundation
import SwiftUI
import VisionKit

/// The camera, reading a book's ISBN barcode: an EAN-13 starting 978 or 979.
/// It reports the first one it sees, once; `onFailure` when the camera cannot be used after all,
/// as when access is refused at the prompt the scanner shows on first use.
struct ISBNScannerView: UIViewControllerRepresentable {
    let onScan: @MainActor (String) -> Void
    let onFailure: @MainActor () -> Void

    nonisolated static let cameraUnavailableMessage =
        "The camera isn't available. Allow camera access for Content Manager in Settings to scan an ISBN."

    /// What a tap on scan leads to.
    enum Gate: Equatable {
        case open
        /// The camera was never asked for: ask, then decide again.
        case askForAccess
        /// Cannot scan, for this reason.
        case refused(String)
    }

    /// The gate on this device, now.
    @MainActor static var gateHere: Gate {
        gate(isSupported: DataScannerViewController.isSupported,
             authorization: AVCaptureDevice.authorizationStatus(for: .video),
             isAvailable: DataScannerViewController.isAvailable)
    }

    /// The device must have the scanner. Then the camera is asked for if it never was, since
    /// the scanner can count itself unavailable until the answer.
    nonisolated static func gate(isSupported: Bool, authorization: AVAuthorizationStatus,
                                 isAvailable: Bool) -> Gate {
        guard isSupported else { return .refused("Scanning isn't available on this device.") }
        switch authorization {
        case .notDetermined: return .askForAccess
        case .denied, .restricted: return .refused(cameraUnavailableMessage)
        default: return isAvailable ? .open : .refused(cameraUnavailableMessage)
        }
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
        context.coordinator.onFailure = onFailure
        guard !scanner.isScanning, !context.coordinator.finished else { return }
        do {
            try scanner.startScanning()
        } catch {
            // Not during the view update: the failure changes the state of the screen.
            let coordinator = context.coordinator
            Task { @MainActor in coordinator.fail() }
        }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan, onFailure: onFailure)
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onScan: @MainActor (String) -> Void
        var onFailure: @MainActor () -> Void
        /// A code was reported, or the failure: nothing more is.
        private(set) var finished = false

        init(onScan: @escaping @MainActor (String) -> Void, onFailure: @escaping @MainActor () -> Void) {
            self.onScan = onScan
            self.onFailure = onFailure
        }

        func fail() {
            guard !finished else { return }
            finished = true
            onFailure()
        }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            fail()
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            guard !finished else { return }
            for item in addedItems {
                guard case .barcode(let barcode) = item,
                      let payload = barcode.payloadStringValue,
                      let isbn = ISBNScannerView.isbn(in: payload) else { continue }
                finished = true
                dataScanner.stopScanning()
                onScan(isbn)
                return
            }
        }
    }
}
