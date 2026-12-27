import AVFoundation
import Photos
import UIKit

/// Owns the `AVCaptureSession` and performs configuration off the main actor.
final class CapturePipeline: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    let photoOutput = AVCapturePhotoOutput()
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

            if let connection = photoOutput.connection(with: .video),
               connection.isVideoRotationAngleSupported(previewRotationAngle) {
                connection.videoRotationAngle = previewRotationAngle
            }

            if let maxDimensions = device.activeFormat.supportedMaxPhotoDimensions.max(by: {
                Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height)
            }) {
                photoOutput.maxPhotoDimensions = maxDimensions
            }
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
        sessionQueue.async { [photoOutput] in
            guard let connection = photoOutput.connection(with: .video),
                  connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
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
