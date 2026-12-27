import AVFoundation
import Photos
import UIKit

/// Owns the `AVCaptureSession` and performs configuration off the main actor.
final class CapturePipeline: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    let photoOutput = AVCapturePhotoOutput()
    /// Feeds the outer display. A session can't split one camera across two preview layers, so the
    /// inner viewfinder keeps the only `AVCaptureVideoPreviewLayer` and other displays draw these frames.
    let subjectFrames = SubjectFrameRelay()
    private let subjectOutput = AVCaptureVideoDataOutput()
    private var subjectRotationAngle: CGFloat = 90
    let sessionQueue = DispatchQueue(label: "com.duopostureguide.camera.session")

    private var videoInput: AVCaptureDeviceInput?
    private var photoContinuation: CheckedContinuation<Data, Error>?

    func configure(with device: AVCaptureDevice, previewRotationAngle: CGFloat) throws {
        try sessionQueue.sync {
            session.beginConfiguration()
            defer { session.commitConfiguration() }

            session.sessionPreset = .photo

            for input in session.inputs {
                session.removeInput(input)
            }
            for output in session.outputs {
                session.removeOutput(output)
            }

            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else { throw CameraError.cannotAddInput }
            session.addInput(input)
            videoInput = input

            guard session.canAddOutput(photoOutput) else { throw CameraError.cannotAddOutput }
            session.addOutput(photoOutput)
            photoOutput.isCameraSensorOrientationCompensationEnabled = false

            // Optional: without it the outer display has no live image, but the viewfinder still works.
            subjectOutput.alwaysDiscardsLateVideoFrames = true
            subjectOutput.setSampleBufferDelegate(subjectFrames, queue: subjectFrames.queue)
            if session.canAddOutput(subjectOutput) {
                session.addOutput(subjectOutput)
            }

            applyCaptureRotationLocked(previewRotationAngle)
            applySubjectRotationLocked()
            applyMaxPhotoDimensionsLocked(for: device)
        }
    }

    func switchCamera(to device: AVCaptureDevice, previewRotationAngle: CGFloat) throws {
        try sessionQueue.sync {
            if videoInput?.device.uniqueID == device.uniqueID, session.inputs.isEmpty == false {
                applyCaptureRotationLocked(previewRotationAngle)
                return
            }

            session.beginConfiguration()
            defer { session.commitConfiguration() }

            let previousInput = videoInput
            if let previousInput {
                session.removeInput(previousInput)
            }

            do {
                let input = try AVCaptureDeviceInput(device: device)
                guard session.canAddInput(input) else { throw CameraError.cannotAddInput }
                session.addInput(input)
                videoInput = input
            } catch {
                if let previousInput, session.canAddInput(previousInput) {
                    session.addInput(previousInput)
                    videoInput = previousInput
                }
                throw error
            }

            if session.outputs.contains(photoOutput) == false {
                guard session.canAddOutput(photoOutput) else { throw CameraError.cannotAddOutput }
                session.addOutput(photoOutput)
                photoOutput.isCameraSensorOrientationCompensationEnabled = false
            }

            applyCaptureRotationLocked(previewRotationAngle)
            applySubjectRotationLocked()
            applyMaxPhotoDimensionsLocked(for: device)
        }
    }

    func startRunning() -> Bool {
        sessionQueue.sync {
            if !session.isRunning {
                session.startRunning()
            }
            return session.isRunning
        }
    }

    func stopRunning() {
        sessionQueue.async { [session] in
            if session.isRunning {
                session.stopRunning()
            }
        }
    }

    func applyCaptureRotation(_ angle: CGFloat) {
        sessionQueue.async { [weak self] in
            self?.applyCaptureRotationLocked(angle)
        }
    }

    func applySubjectRotation(_ angle: CGFloat) {
        sessionQueue.async { [weak self] in
            self?.subjectRotationAngle = angle
            self?.applySubjectRotationLocked()
        }
    }

    func capturePhoto() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            sessionQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: CameraError.deallocated)
                    return
                }
                self.photoContinuation = continuation
                let settings = AVCapturePhotoSettings()
                if self.photoOutput.maxPhotoDimensions.width > 0 {
                    settings.maxPhotoDimensions = self.photoOutput.maxPhotoDimensions
                }
                self.photoOutput.capturePhoto(with: settings, delegate: self)
            }
        }
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let continuation = photoContinuation
        photoContinuation = nil

        if let error {
            continuation?.resume(throwing: error)
            return
        }
        guard let data = photo.fileDataRepresentation() else {
            continuation?.resume(throwing: CameraError.invalidPhoto)
            return
        }
        continuation?.resume(returning: data)
    }

    private func applyCaptureRotationLocked(_ angle: CGFloat) {
        guard let connection = photoOutput.connection(with: .video),
              connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }

    private func applySubjectRotationLocked() {
        guard let connection = subjectOutput.connection(with: .video),
              connection.isVideoRotationAngleSupported(subjectRotationAngle) else { return }
        connection.videoRotationAngle = subjectRotationAngle
    }

    private func applyMaxPhotoDimensionsLocked(for device: AVCaptureDevice) {
        if let maxDimensions = device.activeFormat.supportedMaxPhotoDimensions.max(by: {
            Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height)
        }) {
            photoOutput.maxPhotoDimensions = maxDimensions
        }
    }
}

/// Copies camera frames to every subject-facing display layer that is currently on screen.
final class SubjectFrameRelay: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "com.duopostureguide.camera.subject-frames")

    private let lock = NSLock()
    /// Weak, so a dismissed outer display drops out by itself. Guarded by `lock`.
    private let renderers = NSHashTable<AVSampleBufferVideoRenderer>.weakObjects()

    func add(_ renderer: AVSampleBufferVideoRenderer) {
        lock.lock()
        defer { lock.unlock() }
        renderers.add(renderer)
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        lock.lock()
        let targets = renderers.allObjects
        lock.unlock()
        guard !targets.isEmpty else { return }

        markForImmediateDisplay(sampleBuffer)
        for renderer in targets {
            if renderer.status == .failed || renderer.requiresFlushToResumeDecoding {
                renderer.flush()
            }
            if renderer.isReadyForMoreMediaData {
                renderer.enqueue(sampleBuffer)
            }
        }
    }

    /// Live frames have no playback timeline, so ask the layer to show each one on arrival.
    private func markForImmediateDisplay(_ sampleBuffer: CMSampleBuffer) {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true),
              CFArrayGetCount(attachments) > 0 else { return }
        let first = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
        CFDictionarySetValue(
            first,
            Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
            Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
        )
    }
}

enum CameraError: Error {
    case noCamera
    case cannotAddInput
    case cannotAddOutput
    case invalidPhoto
    case deallocated
}

enum PhotoLibrarySaver {
    /// PhotoKit runs the change block on its own queue, so this must stay off the main actor.
    nonisolated static func saveJPEG(_ data: Data) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: data, options: nil)
        }
    }
}
