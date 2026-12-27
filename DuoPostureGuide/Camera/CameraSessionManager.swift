import AVFoundation
import AVKit
import Observation
import Photos
import UIKit

@MainActor
@Observable
final class CameraSessionManager {
    let pipeline = CapturePipeline()
    var session: AVCaptureSession { pipeline.session }

    var isSessionRunning = false
    var isUsingFallback = false
    var authorizationStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    var photoLibraryStatus: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .addOnly)
    var lastCapturedImage: UIImage?
    var isShowingCaptureFeedback = false
    var isCapturing = false
    var statusMessage: String?
    var activeCameraName = "Rear camera"
    var previewRotationAngle: CGFloat = 90

    private var videoDevice: AVCaptureDevice?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var directionCoordinator: AVCaptureDeviceDirectionCoordinator?
    private var previewObservation: NSKeyValueObservation?
    private var captureObservation: NSKeyValueObservation?
    private weak var previewView: UIView?
    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private var previewLayers: [AVCaptureVideoPreviewLayer] = []
    private var isConfigured = false

    private let preferredRearTypes: [AVCaptureDevice.DeviceType] = [
        .builtInDualWideCamera,
        .builtInTripleCamera,
        .builtInDualCamera,
        .builtInWideAngleCamera,
        .builtInUltraWideCamera
    ]

    func prepare() async {
        authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
        if authorizationStatus == .notDetermined {
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            authorizationStatus = granted ? .authorized : .denied
        }

        photoLibraryStatus = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if photoLibraryStatus == .notDetermined {
            photoLibraryStatus = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        }

        guard authorizationStatus == .authorized else {
            enableFallback(reason: authorizationStatus == .denied
                ? "Camera access is off. Enable it in Settings to use the live viewfinder."
                : "Camera access is required for the live viewfinder.")
            return
        }

        do {
            try configureSessionIfNeeded()
            startRunning()
        } catch {
            enableFallback(reason: "No hardware camera is available. Showing a simulator preview.")
        }
    }

    func stop() {
        pipeline.stopRunning()
        isSessionRunning = false
    }

    func attachPreview(view: UIView, layer: AVCaptureVideoPreviewLayer, isPrimary: Bool) {
        registerPreviewLayer(layer)
        if isPrimary || previewView == nil {
            previewView = view
            previewLayer = layer
            configureRotationCoordinator()
            configureDirectionCoordinator(for: view)
        }
        applyPreviewRotation()
    }

    func registerPreviewLayer(_ layer: AVCaptureVideoPreviewLayer) {
        layer.session = session
        layer.videoGravity = .resizeAspectFill
        if !previewLayers.contains(where: { $0 === layer }) {
            previewLayers.append(layer)
        }
        applyPreviewRotation()
    }

    func capturePhoto() async {
        guard !isCapturing else { return }
        isCapturing = true
        defer { isCapturing = false }

        do {
            let image: UIImage
            if isUsingFallback || !isSessionRunning {
                image = fallbackCaptureImage()
            } else {
                let data = try await pipeline.capturePhoto()
                guard let captured = UIImage(data: data) else { throw CameraError.invalidPhoto }
                image = captured
            }
            lastCapturedImage = image
            await saveToPhotoLibrary(image)
            flashCaptureFeedback()
        } catch {
            statusMessage = "Could not capture a photo."
        }
    }

    private func configureSessionIfNeeded() throws {
        if isConfigured { return }

        let device = try selectRearCamera()
        try pipeline.configure(with: device, previewRotationAngle: previewRotationAngle)
        videoDevice = device
        activeCameraName = device.localizedName
        isConfigured = true
        isUsingFallback = false
        statusMessage = nil
        configureRotationCoordinator()
    }

    private func selectRearCamera() throws -> AVCaptureDevice {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: preferredRearTypes,
            mediaType: .video,
            position: .unspecified
        )

        if let directionCoordinator {
            let backwardIDs = Set(directionCoordinator.deviceDirections.backwardFacingDeviceDescriptors.map(\.uniqueID))
            if let match = discovery.devices.first(where: {
                backwardIDs.contains($0.uniqueID) && preferredRearTypes.contains($0.deviceType)
            }) {
                return match
            }
        }

        if let back = discovery.devices.first(where: { $0.position == .back }) {
            return back
        }

        if let any = discovery.devices.first {
            return any
        }

        if let fallback = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(for: .video) {
            return fallback
        }

        throw CameraError.noCamera
    }

    private func startRunning() {
        let pipeline = self.pipeline
        Task.detached {
            let running = pipeline.startRunning()
            await MainActor.run {
                self.isSessionRunning = running
                if !running {
                    self.enableFallback(reason: "The camera session could not start. Showing a simulator preview.")
                }
            }
        }
    }

    private func configureRotationCoordinator() {
        guard let device = videoDevice else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        rotationCoordinator = coordinator
        previewObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelPreview
            Task { @MainActor in
                self?.previewRotationAngle = angle
                self?.applyPreviewRotation()
            }
        }
        captureObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.initial, .new]) { [weak self] coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelCapture
            Task { @MainActor in
                self?.pipeline.applyCaptureRotation(angle)
            }
        }
    }

    private func configureDirectionCoordinator(for view: UIView) {
        let types = preferredRearTypes + [
            .builtInOuterUltraWideCamera,
            .builtInInnerUltraWideCamera
        ]
        directionCoordinator = AVCaptureDeviceDirectionCoordinator(view: view, deviceTypes: types) { [weak self] map in
            self?.handleDirectionChange(map)
        }
    }

    private func handleDirectionChange(_ map: AVCaptureDeviceDirectionMap) {
        // Photographer frames on the inner display, so keep a camera that faces away from that view.
        let backwardIDs = Set(map.backwardFacingDeviceDescriptors.map(\.uniqueID))
        guard !backwardIDs.isEmpty else { return }
        guard let currentID = videoDevice?.uniqueID, !backwardIDs.contains(currentID) else { return }

        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: preferredRearTypes,
            mediaType: .video,
            position: .unspecified
        )
        guard let replacement = discovery.devices.first(where: { backwardIDs.contains($0.uniqueID) }) else { return }

        do {
            try pipeline.configure(with: replacement, previewRotationAngle: previewRotationAngle)
            videoDevice = replacement
            activeCameraName = replacement.localizedName
            configureRotationCoordinator()
        } catch {
            statusMessage = "Could not switch cameras after a fold."
        }
    }

    private func applyPreviewRotation() {
        let layers = previewLayers.isEmpty ? [previewLayer].compactMap { $0 } : previewLayers
        for layer in layers {
            guard let connection = layer.connection, connection.isVideoRotationAngleSupported(previewRotationAngle) else { continue }
            connection.videoRotationAngle = previewRotationAngle
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = false
            }
        }
    }

    private func saveToPhotoLibrary(_ image: UIImage) async {
        if photoLibraryStatus != .authorized && photoLibraryStatus != .limited {
            photoLibraryStatus = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        }
        guard photoLibraryStatus == .authorized || photoLibraryStatus == .limited else {
            statusMessage = "Photo saved in the app preview. Allow Photos access to keep it in your library."
            return
        }

        guard let jpegData = image.jpegData(compressionQuality: 0.95) else {
            statusMessage = "Captured, but the photo could not be encoded for Photos."
            return
        }

        do {
            try await PhotoLibrarySaver.saveJPEG(jpegData)
            statusMessage = "Saved to Photos."
        } catch {
            statusMessage = "Captured, but Photos could not save the image."
        }
    }

    private func flashCaptureFeedback() {
        isShowingCaptureFeedback = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            isShowingCaptureFeedback = false
        }
    }

    private func enableFallback(reason: String) {
        isUsingFallback = true
        isSessionRunning = false
        statusMessage = reason
        activeCameraName = "Simulator preview"
    }

    private func fallbackCaptureImage() -> UIImage {
        let size = CGSize(width: 864, height: 1152)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            UIColor(red: 0.12, green: 0.14, blue: 0.16, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 36, weight: .semibold),
                .foregroundColor: UIColor.white,
                .paragraphStyle: paragraph
            ]
            let text = "Duo Posture Guide\nSimulator capture"
            text.draw(in: CGRect(x: 40, y: 500, width: 784, height: 160), withAttributes: attrs)
        }
    }
}
