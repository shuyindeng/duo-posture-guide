import AVFoundation
import Testing
@testable import DuoPostureGuide

@Suite("Camera session manager")
@MainActor
struct CameraSessionManagerTests {
    @Test("live preview stays hidden until the capture session is running")
    func livePreviewRequiresRunningSession() {
        let camera = CameraSessionManager()
        camera.authorizationStatus = .authorized
        camera.isUsingFallback = false
        camera.isInterrupted = false
        camera.isSessionRunning = false

        #expect(camera.showsLivePreview == false)

        camera.isSessionRunning = true
        #expect(camera.showsLivePreview)
    }

    @Test("only the inner viewfinder uses a capture preview layer")
    func outerDisplayDoesNotCompeteForPreviewLayer() {
        let inner = PreviewContainerView(isMirrored: false)
        let outer = PreviewContainerView(isMirrored: true)

        #expect(inner.content.layer is AVCaptureVideoPreviewLayer)
        #expect(!(outer.content.layer is AVCaptureVideoPreviewLayer))
        #expect(outer.content.layer is AVSampleBufferDisplayLayer)
    }

    @Test("denied camera access asks for Settings instead of a silent preview")
    func deniedAccessSurfacesPermissionAction() {
        let camera = CameraSessionManager()
        camera.authorizationStatus = .denied
        camera.isUsingFallback = true
        camera.statusMessage = "Camera access is off. Enable it in Settings to use the live viewfinder."

        #expect(camera.needsCameraPermissionAction)
        #expect(camera.showsLivePreview == false)
        #expect(camera.previewPlaceholderTitle == "Camera access needed")
        #expect(camera.previewPlaceholderMessage.contains("Settings"))
    }

    @Test("fallback preview exposes a visible status message")
    func fallbackPreviewHasVisibleCopy() {
        let camera = CameraSessionManager()
        camera.authorizationStatus = .authorized
        camera.isUsingFallback = true
        camera.isSessionRunning = false

        #expect(camera.showsLivePreview == false)
        #expect(camera.previewPlaceholderTitle.isEmpty == false)
        #expect(camera.previewPlaceholderMessage.isEmpty == false)
    }
}
