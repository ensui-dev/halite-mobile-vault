import AVFoundation
import HaliteCore
import HaliteUI
import SwiftUI
import UIKit
import VaultModel

/// Scan a QR code (vault.md §4): a full-screen camera with a frame guide, "Point the camera at the
/// QR code" and a torch toggle. A setup code is added as soon as it's seen; other QR codes are
/// ignored, and after 5 s on one the scanner says so (ScanNotice).
struct ScannerView: View {
    let model: AppModel
    /// Cancel (nothing added) or an account added (`added` true).
    let done: (_ added: Bool) -> Void
    @Environment(\.haliteColors) private var colors
    @Environment(\.openURL) private var openURL
    @State private var camera = CameraScanner()
    @State private var access = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var torch = false
    @State private var notice = ScanNotice()
    @State private var noticeShown = false
    @State private var error: String?
    @State private var errorAt: Date?

    /// Whether this device has a camera to scan with (no camera: the option isn't shown).
    static var available: Bool { AVCaptureDevice.default(for: .video) != nil }

    var body: some View {
        NavigationStack {
            Group {
                if access == .authorized { scanning } else { noAccess }
            }
            .navigationTitle("Scan a QR code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { done(false) } }
                if access == .authorized && camera.hasTorch {
                    ToolbarItem(placement: .primaryAction) {
                        // Phosphor's flashlight: Regular while off, Fill while on.
                        Button { torch.toggle() } label: {
                            HaliteIconView(torch ? .flashlightFill : .flashlight, size: 24)
                        }
                        .accessibilityLabel(torch ? "Turn off torch" : "Turn on torch")
                    }
                }
            }
        }
        .onChange(of: torch) { _, on in camera.setTorch(on) }
        // Coming back from Settings with the camera allowed.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            access = AVCaptureDevice.authorizationStatus(for: .video)
        }
        .onDisappear { camera.stop() }
    }

    // MARK: Scanning

    private var scanning: some View {
        ZStack {
            CameraPreview(session: camera.session).ignoresSafeArea()
            VStack(spacing: 16) {
                Spacer()
                RoundedRectangle(cornerRadius: 24)
                    .strokeBorder(.white, lineWidth: 3)
                    .frame(width: 260, height: 260)
                    .accessibilityHidden(true)
                VStack(spacing: 8) {
                    Text("Point the camera at the QR code")
                        .font(HaliteType.body)
                        .foregroundStyle(colors.textDefault)
                    if noticeShown {
                        Text(ScanNotice.sentence)
                            .font(HaliteType.body)
                            .foregroundStyle(colors.textDefault)
                    }
                    if let error {
                        Text(error)
                            .font(HaliteType.body)
                            .foregroundStyle(colors.danger)
                    }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(colors.surfaceRaised, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 24)
                Spacer()
            }
        }
        .task {
            guard let scanner = model.frameScanner() else { return done(false) }
            camera.start(scanner) { result in handle(result) }
        }
    }

    /// One frame's result, on the main thread.
    private func handle(_ result: Result<ScanResult, Error>) {
        let now = Date()
        switch result {
        case .success(let scan):
            if case .added(let id) = scan {
                camera.stop()
                model.scanned(id)
                done(true)
                return
            }
            let shown = notice.frame(scan, at: now)
            if shown && !noticeShown { announce(ScanNotice.sentence) }
            noticeShown = shown
            // A refused setup code's sentence goes 2 s after it was last seen, like the notice.
            if let errorAt, now.timeIntervalSince(errorAt) >= ScanNotice.hideAfter { error = nil }
        case .failure(let e):
            let sentence = describe(e)
            if sentence != error { announce(sentence) }
            error = sentence
            errorAt = now
            noticeShown = notice.frame(.nothing, at: now)
        }
    }

    /// Announced politely (vault.md §4): it doesn't cut off what VoiceOver is saying.
    private func announce(_ text: String) {
        var said = AttributedString(text)
        said.accessibilitySpeechAnnouncementPriority = .low
        AccessibilityNotification.Announcement(said).post()
    }

    // MARK: No camera permission

    private var noAccess: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Halite Vault needs the camera to scan QR codes. You can also paste the setup link or enter the setup key.")
                .font(HaliteType.body)
                .foregroundStyle(colors.textDefault)
            Spacer()
            if access == .notDetermined {
                Button {
                    Task {
                        _ = await AVCaptureDevice.requestAccess(for: .video)
                        access = AVCaptureDevice.authorizationStatus(for: .video)
                    }
                } label: { Text("Allow camera").frame(maxWidth: .infinity) }
                    .buttonStyle(.halite(.primary))
            } else {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: { Text("Open settings").frame(maxWidth: .infinity) }
                    .buttonStyle(.halite(.primary))
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The capture session: the back camera's frames, each one's brightness plane handed to the core
/// off the main thread. Late frames are dropped, so the core reads one frame at a time.
@Observable
final class CameraScanner: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private let queue = DispatchQueue(label: "sh.halite.vault.scanner")
    @ObservationIgnored private var scanner: FrameScanner?
    @ObservationIgnored private var onResult: (@MainActor (Result<ScanResult, Error>) -> Void)?
    @ObservationIgnored private var device: AVCaptureDevice?
    /// Set on the session queue once the frame reader is done (an account was added).
    @ObservationIgnored private var finished = false
    private(set) var hasTorch = false

    func start(_ scanner: FrameScanner, onResult: @escaping @MainActor (Result<ScanResult, Error>) -> Void) {
        self.scanner = scanner
        self.onResult = onResult
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else { return }
        self.device = device
        hasTorch = device.hasTorch
        let output = AVCaptureVideoDataOutput()
        // 8-bit luma first: the core reads the brightness plane.
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.beginConfiguration()
        session.sessionPreset = .hd1280x720
        if session.canAddInput(input) { session.addInput(input) }
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        queue.async { [session] in session.startRunning() }
    }

    func stop() {
        queue.async { [weak self] in
            self?.finished = true
            self?.session.stopRunning()
        }
    }

    func setTorch(_ on: Bool) {
        guard let device, device.hasTorch, (try? device.lockForConfiguration()) != nil else { return }
        device.torchMode = on ? .on : .off
        device.unlockForConfiguration()
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard !finished, let scanner, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        let width = CVPixelBufferGetWidthOfPlane(pixels, 0)
        let height = CVPixelBufferGetHeightOfPlane(pixels, 0)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(pixels, 0)
        let luma = CVPixelBufferGetBaseAddressOfPlane(pixels, 0).map { Data(bytes: $0, count: stride * height) }
        CVPixelBufferUnlockBaseAddress(pixels, .readOnly)
        guard let luma else { return }
        let result = Result { try scanner.scan(luma: luma, width: width, height: height, rowStride: stride) }
        if case .success(.added) = result { finished = true }
        let deliver = onResult
        Task { @MainActor in deliver?(result) }
    }
}

/// The camera's live picture.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.preview.session = session
        view.preview.videoGravity = .resizeAspectFill
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}
}
