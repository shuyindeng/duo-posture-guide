import AVFoundation
import SwiftUI
import UIKit

struct CameraPreviewView: View {
    @Bindable var camera: CameraSessionManager
    var mirrored: Bool = false

    var body: some View {
        CameraPreviewRepresentable(
            camera: camera,
            mirrored: mirrored,
            showsLivePreview: camera.showsLivePreview,
            placeholderTitle: camera.previewPlaceholderTitle,
            placeholderMessage: camera.previewPlaceholderMessage,
            previewGeneration: camera.previewGeneration
        )
    }
}

private struct CameraPreviewRepresentable: UIViewRepresentable {
    let camera: CameraSessionManager
    var mirrored: Bool
    var showsLivePreview: Bool
    var placeholderTitle: String
    var placeholderMessage: String
    var previewGeneration: Int

    func makeUIView(context: Context) -> PreviewContainerView {
        let view = PreviewContainerView(isMirrored: mirrored)
        view.updatePlaceholder(title: placeholderTitle, message: placeholderMessage)
        view.setLivePreviewVisible(showsLivePreview)
        switch view.content {
        case .viewfinder(let layer):
            camera.attachViewfinder(view: view, layer: layer)
        case .subject(let layer):
            camera.attachSubjectDisplay(layer: layer)
        }
        return view
    }

    func updateUIView(_ uiView: PreviewContainerView, context: Context) {
        uiView.updatePlaceholder(title: placeholderTitle, message: placeholderMessage)
        uiView.setLivePreviewVisible(showsLivePreview)
        _ = previewGeneration
    }
}

final class PreviewContainerView: UIView {
    enum Content {
        /// Inner display. Only one of these can receive video from the session.
        case viewfinder(AVCaptureVideoPreviewLayer)
        /// Mirrored, subject-facing display, drawn from video frames.
        case subject(AVSampleBufferDisplayLayer)

        var layer: CALayer {
            switch self {
            case .viewfinder(let layer): layer
            case .subject(let layer): layer
            }
        }
    }

    let content: Content
    let isMirrored: Bool

    private let fallbackView = FallbackPreviewView()

    init(isMirrored: Bool) {
        self.isMirrored = isMirrored
        if isMirrored {
            let displayLayer = AVSampleBufferDisplayLayer()
            displayLayer.videoGravity = .resizeAspectFill
            content = .subject(displayLayer)
        } else {
            let previewLayer = AVCaptureVideoPreviewLayer()
            previewLayer.videoGravity = .resizeAspectFill
            content = .viewfinder(previewLayer)
        }
        super.init(frame: .zero)
        backgroundColor = .black
        layer.addSublayer(content.layer)

        fallbackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(fallbackView)
        NSLayoutConstraint.activate([
            fallbackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            fallbackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            fallbackView.topAnchor.constraint(equalTo: topAnchor),
            fallbackView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        applyMirror()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        content.layer.frame = bounds
        applyMirror()
    }

    func setLivePreviewVisible(_ visible: Bool) {
        fallbackView.isHidden = visible
        content.layer.isHidden = !visible
    }

    func updatePlaceholder(title: String, message: String) {
        fallbackView.update(title: title, message: message)
    }

    private func applyMirror() {
        // Mirror only the live camera layer. Fallback labels and outer chrome stay upright.
        content.layer.setAffineTransform(isMirrored ? CGAffineTransform(scaleX: -1, y: 1) : .identity)
        fallbackView.transform = .identity
    }
}

final class FallbackPreviewView: UIView {
    private let gradient = CAGradientLayer()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        gradient.colors = [
            UIColor(red: 0.18, green: 0.22, blue: 0.28, alpha: 1).cgColor,
            UIColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 1).cgColor
        ]
        gradient.startPoint = CGPoint(x: 0.2, y: 0)
        gradient.endPoint = CGPoint(x: 0.8, y: 1)
        layer.addSublayer(gradient)

        titleLabel.font = .systemFont(ofSize: 22, weight: .semibold)
        titleLabel.textColor = .white
        titleLabel.textAlignment = .center

        subtitleLabel.font = .systemFont(ofSize: 14, weight: .regular)
        subtitleLabel.textColor = UIColor.white.withAlphaComponent(0.72)
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24)
        ])
        update(
            title: "Starting camera",
            message: "The live rear-camera viewfinder will appear here."
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradient.frame = bounds
    }

    func update(title: String, message: String) {
        titleLabel.text = title
        subtitleLabel.text = message
    }
}
