import AVFoundation
import SwiftUI
import UIKit

enum CameraProblem: Equatable {
    case denied
    case unavailable
}

/// Camera QR scanner. `onCode` returns true when the code was accepted; the
/// scanner then stops, otherwise it keeps looking. `onProblem` reports a
/// camera that is off or missing, which the pairing screen explains.
struct QRScannerView: UIViewControllerRepresentable {
    var onCode: (String) -> Bool
    var onProblem: (CameraProblem) -> Void = { _ in }

    func makeUIViewController(context: Context) -> QRScannerViewController {
        let vc = QRScannerViewController()
        vc.onCode = onCode
        vc.onProblem = onProblem
        return vc
    }

    func updateUIViewController(_ vc: QRScannerViewController, context: Context) {
        vc.onCode = onCode
        vc.onProblem = onProblem
    }
}

final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Bool)?
    var onProblem: ((CameraProblem) -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "qr-scanner")
    private var preview: AVCaptureVideoPreviewLayer?
    private var done = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(white: 0.08, alpha: 1)

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configure()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async { granted ? self.configure() : self.onProblem?(.denied) }
            }
        default:
            onProblem?(.denied)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let s = session
        sessionQueue.async { if s.isRunning { s.stopRunning() } }
    }

    private func configure() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            onProblem?(.unavailable)
            return
        }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.insertSublayer(layer, at: 0)
        preview = layer
        let s = session
        sessionQueue.async { s.startRunning() }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard !done else { return }
        for case let code as AVMetadataMachineReadableCodeObject in objects {
            guard let text = code.stringValue, onCode?(text) == true else { continue }
            done = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            let s = session
            sessionQueue.async { s.stopRunning() }
            return
        }
    }
}
