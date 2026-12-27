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
    var previewGeneration = 0
    var isInterrupted = false

    var showsLivePreview: Bool {
        authorizationStatus == .authorized && isSessionRunning && !isUsingFallback && !isInterrupted
    }

    var needsCameraPermissionAction: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    var previewPlaceholderTitle: String {
        if needsCameraPermissionAction {
            return "Camera access needed"
        }
        if isInterrupted {
            return "Camera paused"
        }
        if isUsingFallback {
            #if targetEnvironment(simulator)
            return "Simulator preview"
            #else
            return "Camera unavailable"
            #endif
        }
        if authorizationStatus == .notDetermined {
            return "Waiting for camera access"
        }
        return "Starting camera"
    }

    var previewPlaceholderMessage: String {
        if let statusMessage, !statusMessage.isEmpty {
            return statusMessage
        }
        if needsCameraPermissionAction {
            return "Enable Camera in Settings to use the live viewfinder and outer display."
        }
        if isInterrupted {
            return "The camera session was interrupted. Preview will resume automatically."
        }
        if isUsingFallback {
            #if targetEnvironment(simulator)
            return "No hardware camera on this device.\nPose guide controls still work."
            #else
            return "The rear camera could not start. Check permissions and try again."
            #endif
        }
        return "The live rear-camera viewfinder will appear here."
    }

    private var videoDevice: AVCaptureDevice?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var directionCoordinator: AVCaptureDeviceDirectionCoordinator?
    private var latestDirectionMap: AVCaptureDeviceDirectionMap?
    private var previewObservation: NSKeyValueObservation?
    private var captureObservation: NSKeyValueObservation?
    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private weak var subjectLayer: AVSampleBufferDisplayLayer?
    private var subjectRotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var subjectObservation: NSKeyValueObservation?
    private var isConfigured = false
    private var isPreparing = false
    private var wantsSessionRunning = false
    private var notificationTokens: [NSObjectProtocol] = []

    private let preferredRearTypes: [AVCaptureDevice.DeviceType] = [
        .builtInDualWideCamera,
        .builtInTripleCamera,
        .builtInDualCamera,
        .builtInWideAngleCamera,
        .builtInUltraWideCamera
    ]

    init() {
        observeSessionNotifications()
    }

    func prepare() async {
        wantsSessionRunning = true
        guard !isPreparing else { return }
        isPreparing = true
        defer { isPreparing = false }

        authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
        if authorizationStatus == .notDetermined {
            statusMessage = "Allow camera access to show the live viewfinder."
            bumpPreviewGeneration()
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            authorizationStatus = granted ? .authorized : .denied
        }

        guard authorizationStatus == .authorized else {
            enableFallback(reason: authorizationStatus == .restricted
                ? "Camera access is restricted on this device."
                : "Camera access is off. Enable it in Settings to use the live viewfinder.")
            return
        }

        #if targetEnvironment(simulator)
        if AVCaptureDevice.default(for: .video) == nil {
            enableFallback(reason: "No hardware camera on this device. Pose guide controls still work.")
            return
        }
        #endif

        do {
            try configureSessionIfNeeded()
            try selectDirectionAwareCameraIfNeeded()
            startRunning()
        } catch {
            enableFallback(reason: cameraSetupFailureMessage(for: error))
        }
    }

    func stop() {
        wantsSessionRunning = false
        pipeline.stopRunning()
        isSessionRunning = false
        bumpPreviewGeneration()
    }

    /// Connects the inner viewfinder, the only view allowed to own a preview layer on this session.
    func attachViewfinder(view: UIView, layer: AVCaptureVideoPreviewLayer) {
        if let previewLayer, previewLayer !== layer {
            previewLayer.session = nil
        }
        previewLayer = layer
        layer.videoGravity = .resizeAspectFill
        configureRotationCoordinator()
        configureDirectionCoordinator(for: view)
        refreshPreviewLayer()
    }

    /// Connects a subject-facing view, which draws video frames instead of using a preview layer.
    func attachSubjectDisplay(layer: AVSampleBufferDisplayLayer) {
        subjectLayer = layer
        pipeline.subjectFrames.add(layer.sampleBufferRenderer)
        configureSubjectRotationCoordinator()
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

    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func configureSessionIfNeeded() throws {
        if isConfigured { return }

        let device = try selectRearCamera()
        try pipeline.configure(with: device, previewRotationAngle: previewRotationAngle)
        videoDevice = device
        activeCameraName = device.localizedName
        isConfigured = true
        isUsingFallback = false
        isInterrupted = false
        statusMessage = nil
        configureRotationCoordinator()
        configureSubjectRotationCoordinator()
        bumpPreviewGeneration()
    }

    private func selectRearCamera() throws -> AVCaptureDevice {
        if let directed = cameraMatchingCurrentDirection() {
            return directed
        }

        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: preferredRearTypes,
            mediaType: .video,
            position: .back
        )

        if let preferred = firstPreferredDevice(in: discovery.devices) {
            return preferred
        }

        if let fallback = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back) {
            return fallback
        }

        throw CameraError.noCamera
    }

    private func cameraMatchingCurrentDirection() -> AVCaptureDevice? {
        guard let map = latestDirectionMap else { return nil }
        let backwardIDs = map.backwardFacingDeviceDescriptors.map(\.uniqueID)
        guard !backwardIDs.isEmpty else { return nil }

        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: preferredRearTypes,
            mediaType: .video,
            position: .back
        )
        // When unfolded, the outer front camera also counts as backward facing. Never pick it here.
        return firstPreferredDevice(in: discovery.devices.filter { backwardIDs.contains($0.uniqueID) })
    }

    private func firstPreferredDevice(in devices: [AVCaptureDevice]) -> AVCaptureDevice? {
        for type in preferredRearTypes {
            if let match = devices.first(where: { $0.deviceType == type }) {
                return match
            }
        }
        return devices.first
    }

    private func selectDirectionAwareCameraIfNeeded() throws {
        guard let replacement = cameraMatchingCurrentDirection() else { return }
        guard replacement.uniqueID != videoDevice?.uniqueID else { return }
        try pipeline.switchCamera(to: replacement, previewRotationAngle: previewRotationAngle)
        videoDevice = replacement
        activeCameraName = replacement.localizedName
        configureRotationCoordinator()
        configureSubjectRotationCoordinator()
        refreshPreviewLayer()
    }

    private func startRunning() {
        let pipeline = self.pipeline
        Task.detached {
            let running = pipeline.startRunning()
            await MainActor.run {
                guard self.wantsSessionRunning else {
                    if running {
                        pipeline.stopRunning()
                    }
                    self.isSessionRunning = false
                    self.bumpPreviewGeneration()
                    return
                }
                self.isSessionRunning = running
                if running {
                    self.isUsingFallback = false
                    self.isInterrupted = false
                    self.statusMessage = nil
                    self.refreshPreviewLayer()
                } else {
                    self.enableFallback(reason: "The camera session could not start.")
                }
                self.bumpPreviewGeneration()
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

    /// The outer display faces the other way, so it needs its own horizon-level angle.
    private func configureSubjectRotationCoordinator() {
        guard let device = videoDevice, let subjectLayer else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: subjectLayer)
        subjectRotationCoordinator = coordinator
        subjectObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelPreview
            Task { @MainActor in
                self?.pipeline.applySubjectRotation(angle)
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
        latestDirectionMap = map
        // Photographer frames on the inner display, so keep a camera that faces away from that view.
        let backwardIDs = Set(map.backwardFacingDeviceDescriptors.map(\.uniqueID))
        guard !backwardIDs.isEmpty else { return }
        if let currentID = videoDevice?.uniqueID, backwardIDs.contains(currentID) {
            applyPreviewRotation()
            return
        }

        // Don't call AVFoundation from the coordinator callback; hop to the session owner.
        Task { @MainActor in
            do {
                try self.selectDirectionAwareCameraIfNeeded()
                if self.wantsSessionRunning, self.isConfigured, !self.pipeline.session.isRunning {
                    self.startRunning()
                }
            } catch {
                self.statusMessage = "Could not switch cameras after a fold."
                self.bumpPreviewGeneration()
            }
        }
    }

    private func applyPreviewRotation() {
        guard let connection = previewLayer?.connection else { return }
        connection.isEnabled = true
        if connection.isVideoRotationAngleSupported(previewRotationAngle) {
            connection.videoRotationAngle = previewRotationAngle
        }
        applyMirroring(on: connection)
    }

    private func applyMirroring(on connection: AVCaptureConnection) {
        guard connection.isVideoMirroringSupported else { return }

        let uniqueID = videoDevice?.uniqueID
        let isFacingForward = latestDirectionMap?.forwardFacingDeviceDescriptors.contains { $0.uniqueID == uniqueID } ?? false
        let isFacingBackward = latestDirectionMap?.backwardFacingDeviceDescriptors.contains { $0.uniqueID == uniqueID } ?? false
        let isFrontCamera = videoDevice?.position == .front
        let needsOverride = (isFacingForward && !isFrontCamera) || (isFacingBackward && isFrontCamera)

        connection.automaticallyAdjustsVideoMirroring = false
        if needsOverride {
            connection.isVideoMirrored = isFacingForward
        } else {
            connection.isVideoMirrored = false
        }
    }

    private func refreshPreviewLayer() {
        // Reassigning the same session would tear down and rebuild a working connection.
        if let previewLayer, previewLayer.session !== session {
            previewLayer.session = session
        }
        applyPreviewRotation()
        bumpPreviewGeneration()
    }

    private func bumpPreviewGeneration() {
        previewGeneration += 1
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
        #if targetEnvironment(simulator)
        activeCameraName = "Simulator preview"
        #else
        activeCameraName = "Camera unavailable"
        #endif
        bumpPreviewGeneration()
    }

    private func cameraSetupFailureMessage(for error: Error) -> String {
        #if targetEnvironment(simulator)
        return "No hardware camera is available. Showing a simulator preview."
        #else
        if let cameraError = error as? CameraError {
            switch cameraError {
            case .noCamera:
                return "No rear camera is available on this device."
            case .cannotAddInput:
                return "The rear camera could not be added to the capture session."
            case .cannotAddOutput:
                return "Photo capture could not be added to the camera session."
            case .invalidPhoto, .deallocated:
                return "The camera session could not be configured."
            }
        }
        return "The camera session could not be configured."
        #endif
    }

    private func observeSessionNotifications() {
        let center = NotificationCenter.default
        notificationTokens.append(center.addObserver(
            forName: AVCaptureSession.wasInterruptedNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isInterrupted = true
                self?.isSessionRunning = self?.session.isRunning ?? false
                self?.statusMessage = "The camera session was interrupted."
                self?.bumpPreviewGeneration()
            }
        })
        notificationTokens.append(center.addObserver(
            forName: AVCaptureSession.interruptionEndedNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isInterrupted = false
                if self.wantsSessionRunning {
                    self.startRunning()
                }
            }
        })
        notificationTokens.append(center.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            let message = (notification.userInfo?[AVCaptureSessionErrorKey] as? NSError)?.localizedDescription
                ?? "The camera session hit a runtime error."
            Task { @MainActor in
                guard let self else { return }
                self.statusMessage = message
                if self.wantsSessionRunning {
                    self.isConfigured = false
                    await self.prepare()
                } else {
                    self.bumpPreviewGeneration()
                }
            }
        })
        notificationTokens.append(center.addObserver(
            forName: AVCaptureSession.didStartRunningNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.wantsSessionRunning else { return }
                self.isSessionRunning = true
                self.isUsingFallback = false
                self.isInterrupted = false
                self.refreshPreviewLayer()
            }
        })
        notificationTokens.append(center.addObserver(
            forName: AVCaptureSession.didStopRunningNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isSessionRunning = false
                self?.bumpPreviewGeneration()
            }
        })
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
            #if targetEnvironment(simulator)
            let text = "Duo Posture Guide\nSimulator capture"
            #else
            let text = "Duo Posture Guide\nPreview capture"
            #endif
            text.draw(in: CGRect(x: 40, y: 500, width: 784, height: 160), withAttributes: attrs)
        }
    }
}
