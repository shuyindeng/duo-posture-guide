import AVFoundation
import SwiftUI
import UIKit

struct CameraPreviewView: UIViewRepresentable {
    let camera: CameraSessionManager
    var mirrored: Bool = false

    func makeUIView(context: Context) -> PreviewContainerView {
        let view = PreviewContainerView()
        view.previewLayer.session = camera.session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.isMirrored = mirrored
        view.setFallbackVisible(camera.isUsingFallback || !camera.isSessionRunning)
        camera.attachPreview(view: view, layer: view.previewLayer, isPrimary: !mirrored)
        return view
    }

    func updateUIView(_ uiView: PreviewContainerView, context: Context) {
        uiView.isMirrored = mirrored
        uiView.previewLayer.session = camera.session
        uiView.setFallbackVisible(camera.isUsingFallback || !camera.isSessionRunning)
        camera.registerPreviewLayer(uiView.previewLayer)
    }
}

final class PreviewContainerView: UIView {
    let previewLayer = AVCaptureVideoPreviewLayer()

    var isMirrored = false {
        didSet { applyMirror() }
    }

    private let fallbackView = FallbackPreviewView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        previewLayer.videoGravity = .resizeAspectFill
        layer.addSublayer(previewLayer)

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
        previewLayer.frame = bounds
        applyMirror()
    }

    func setFallbackVisible(_ visible: Bool) {
        fallbackView.isHidden = !visible
        previewLayer.isHidden = visible
    }

    private func applyMirror() {
        // Mirror only the live camera layer. Fallback labels and outer chrome stay upright.
        previewLayer.setAffineTransform(isMirrored ? CGAffineTransform(scaleX: -1, y: 1) : .identity)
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

        titleLabel.text = "Simulator preview"
        titleLabel.font = .systemFont(ofSize: 22, weight: .semibold)
        titleLabel.textColor = .white
        titleLabel.textAlignment = .center

        subtitleLabel.text = "No hardware camera on this device.\nPose guide controls still work."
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
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradient.frame = bounds
    }
}
