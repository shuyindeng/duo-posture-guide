import SwiftUI

struct CameraRootView: View {
    @State private var model: PoseGuideSessionModel
    @State private var camera = CameraSessionManager()
    @Environment(\.scenePhase) private var scenePhase

    init(catalog: PoseCatalog) {
        _model = State(initialValue: PoseGuideSessionModel(catalog: catalog))
    }

    init(poses: [TravelPose]) {
        _model = State(initialValue: PoseGuideSessionModel(poses: poses))
    }

    var body: some View {
        @Bindable var model = model

        InnerPhotographerView(
            model: model,
            camera: camera,
            showsSimulatorOuterPreview: camera.isUsingFallback || !model.isAccessoryAvailable
        )
        .sceneAccessory {
            CameraCaptureAccessory(isEnabled: $model.isOuterGuideEnabled) {
                OuterDuoPreviewAccessoryView(model: model, camera: camera)
            }
            .onAvailabilityChange { available in
                Task { @MainActor in
                    model.setAccessoryAvailable(available)
                }
            }
        }
        .task {
            await camera.prepare()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task { await camera.prepare() }
            case .background:
                camera.stop()
            case .inactive:
                break
            @unknown default:
                break
            }
        }
        .preferredColorScheme(.dark)
    }
}

#Preview("Inner photographer") {
    let catalog = try! PoseCatalogLoader.load()
    CameraRootView(catalog: catalog)
}

#Preview("Outer subject card") {
    let catalog = try! PoseCatalogLoader.load()
    let model = PoseGuideSessionModel(catalog: catalog)
    let camera = CameraSessionManager()
    OuterDuoPreviewAccessoryView(model: model, camera: camera)
        .onAppear {
            if let pose = catalog.poses.first {
                model.pushPose(pose)
            }
        }
}
