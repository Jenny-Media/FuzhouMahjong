import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit
import VisionKit

struct BoardQRCode: View {
    let address: String
    @Environment(\.displayScale) private var displayScale

    private static let context = CIContext()

    var body: some View {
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
            .accessibilityLabel("棋局邀请二维码")
            .accessibilityHint("请好友扫码加入棋局。")
        } else {
            Label("无法生成邀请二维码", systemImage: "exclamationmark.triangle")
        }
    }

    private var qrImage: CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(address.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        return Self.context.createCGImage(output, from: output.extent)
    }
}

struct BoardScanner: View {
    let onAddress: (URL) -> Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var phase = Phase.checking
    @State private var wrongCode = false

    private enum Phase {
        case checking, scanning, denied, unavailable, finished
    }

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .checking:
                    ProgressView("正在打开相机…")
                case .scanning:
                    VStack(spacing: 0) {
                        BoardCamera(onRead: read) {
                            if phase == .scanning { phase = .unavailable }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel("二维码取景框")
                        Group {
                            if wrongCode {
                                Label("这不是有效的棋局邀请，请重新扫描。", systemImage: "exclamationmark.triangle")
                            } else {
                                Text("请将相机对准好友的棋局邀请二维码。")
                            }
                        }
                        .multilineTextAlignment(.center)
                        .padding()
                    }
                case .denied:
                    ContentUnavailableView("未允许访问相机", systemImage: "camera.fill",
                                           description: Text("请在“设置”中允许访问相机，或输入邀请码加入棋局。"))
                case .unavailable:
                    ContentUnavailableView("无法使用相机", systemImage: "qrcode.viewfinder",
                                           description: Text("请返回并输入好友的邀请码加入棋局。"))
                case .finished:
                    Color.clear
                }
            }
            .navigationTitle("扫描邀请二维码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", action: close)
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

    private func read(_ url: URL?) -> Bool {
        guard phase == .scanning else { return true }
        guard let url, onAddress(url) else {
            if !wrongCode {
                wrongCode = true
                UIAccessibility.post(notification: .announcement,
                                     argument: String(localized: "这不是有效的棋局邀请，请重新扫描。"))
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

private struct BoardCamera: UIViewControllerRepresentable {
    let onRead: (URL?) -> Bool
    let onFailure: () -> Void

    func makeUIViewController(context: Context) -> Host { Host(self) }

    func updateUIViewController(_ controller: Host, context: Context) {
        controller.camera = self
    }

    static func dismantleUIViewController(_ controller: Host, coordinator: ()) {
        controller.stop()
    }

    final class Host: UIViewController, DataScannerViewControllerDelegate {
        var camera: BoardCamera
        private let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            isGuidanceEnabled: false, isHighlightingEnabled: true
        )

        init(_ camera: BoardCamera) {
            self.camera = camera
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
