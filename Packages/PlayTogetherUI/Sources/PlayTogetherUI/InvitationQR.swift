import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit
import VisionKit

public struct InvitationQRCode: View {
    private let url: URL
    private let labels: LobbyLabels

    public init(url: URL, labels: @escaping LobbyLabels) {
        self.url = url
        self.labels = labels
    }

    @Environment(\.displayScale) private var displayScale

    private static let context = CIContext()

    public var body: some View {
        if let image = qrImage {
            GeometryReader { proxy in
                // Keep every module on whole display pixels with four clear modules on each side.
                let modules = CGFloat(image.width)
                let pixels = min(proxy.size.width, proxy.size.height) * displayScale
                let pitch = (pixels / (modules + 8)).rounded(.down)
                let side = modules * pitch / displayScale
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: side, height: side)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white)
            }
            .aspectRatio(1, contentMode: .fit)
            .accessibilityIgnoresInvertColors()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(labels(.qrCode)))
            .accessibilityHint(Text(labels(.qrHint)))
        } else {
            Label(labels(.qrFailed), systemImage: "exclamationmark.triangle")
        }
    }

    private var qrImage: CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        return Self.context.createCGImage(output, from: output.extent)
    }
}

/// The app accepts only its own invitation URLs. Returning false keeps the scanner active.
public struct InvitationScanner: View {
    private let labels: LobbyLabels
    private let onAddress: @MainActor (URL) -> Bool

    public init(labels: @escaping LobbyLabels, onAddress: @escaping @MainActor (URL) -> Bool) {
        self.labels = labels
        self.onAddress = onAddress
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var phase = Phase.checking
    @State private var wrongCode = false

    private enum Phase {
        case checking, scanning, denied, unavailable, finished
    }

    public var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .checking:
                    LobbyProgress(title: labels(.openingCamera))
                case .scanning:
                    VStack(spacing: 0) {
                        InvitationCamera(highlight: !reduceMotion, onRead: read) {
                            if phase == .scanning { phase = .unavailable }
                        }
                        .id(reduceMotion)
                        .frame(maxWidth: .infinity, minHeight: 120, maxHeight: .infinity)
                        .accessibilityLabel(Text(labels(.viewfinder)))
                        ViewThatFits(in: .vertical) {
                            scanPrompt.fixedSize(horizontal: false, vertical: true)
                            ScrollView { scanPrompt }
                        }
                    }
                case .denied:
                    ContentUnavailableView(labels(.cameraDenied), systemImage: "camera.fill",
                                           description: Text(labels(.cameraDeniedHint)))
                case .unavailable:
                    ContentUnavailableView(labels(.cameraUnavailable), systemImage: "qrcode.viewfinder",
                                           description: Text(labels(.cameraUnavailableHint)))
                case .finished:
                    Color.clear
                }
            }
            .navigationTitle(labels(.scan))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(labels(.close), action: close)
                }
            }
        }
        .task(id: scenePhase) {
            guard phase != .finished else { return }
            phase = .checking
            guard scenePhase == .active else { return }
            guard DataScannerViewController.isSupported else { phase = .unavailable; return }
            if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                _ = await AVCaptureDevice.requestAccess(for: .video)
            }
            guard !Task.isCancelled, phase != .finished else { return }
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                wrongCode = false
                phase = DataScannerViewController.isAvailable ? .scanning : .unavailable
            case .denied:
                phase = .denied
            default:
                phase = .unavailable
            }
        }
    }

    private var scanPrompt: some View {
        Group {
            if wrongCode {
                Label(labels(.invalidInvite), systemImage: "exclamationmark.triangle")
            } else {
                Text(labels(.scanHint))
            }
        }
        .multilineTextAlignment(.center)
        .padding()
    }

    private func read(_ url: URL?) -> Bool {
        guard phase == .scanning else { return true }
        guard let url, onAddress(url) else {
            if !wrongCode {
                wrongCode = true
                UIAccessibility.post(notification: .announcement,
                                     argument: String(localized: labels(.invalidInvite)))
            }
            return false
        }
        close()
        return true
    }

    private func close() {
        phase = .finished
        dismiss()
    }
}

private struct InvitationCamera: UIViewControllerRepresentable {
    let highlight: Bool
    let onRead: @MainActor (URL?) -> Bool
    let onFailure: @MainActor () -> Void

    func makeUIViewController(context: Context) -> Host { Host(self) }

    func updateUIViewController(_ controller: Host, context: Context) {
        controller.camera = self
    }

    static func dismantleUIViewController(_ controller: Host, coordinator: ()) {
        controller.stop()
    }

    final class Host: UIViewController, DataScannerViewControllerDelegate {
        var camera: InvitationCamera
        private let scanner: DataScannerViewController

        init(_ camera: InvitationCamera) {
            self.camera = camera
            scanner = DataScannerViewController(
                recognizedDataTypes: [.barcode(symbologies: [.qr])],
                isGuidanceEnabled: false, isHighlightingEnabled: camera.highlight
            )
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidLoad() {
            super.viewDidLoad()
            addChild(scanner)
            scanner.view.frame = view.bounds
            scanner.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(scanner.view)
            scanner.didMove(toParent: self)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            scanner.delegate = self
            do { try scanner.startScanning() }
            catch {
                stop()
                camera.onFailure()
            }
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            stop()
        }

        func stop() {
            scanner.delegate = nil
            scanner.stopScanning()
        }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            guard scanner.isScanning else { return }
            for case .barcode(let code) in items {
                let url = code.payloadStringValue.flatMap { URL(string: $0, encodingInvalidCharacters: false) }
                if camera.onRead(url) {
                    stop()
                    return
                }
            }
        }

        func dataScanner(_ scanner: DataScannerViewController,
                         becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            stop()
            camera.onFailure()
        }
    }
}
