import SwiftUI

struct InnerPhotographerView: View {
    @Bindable var model: PoseGuideSessionModel
    @Bindable var camera: CameraSessionManager
    var showsSimulatorOuterPreview: Bool

    @State private var isShowingOuterPreview = false
    @State private var isShowingSettings = false

    var body: some View {
        GeometryReader { proxy in
            let occlusions = proxy.reservedRegions(kind: .occlusion)
            let divisions = proxy.reservedRegions(kind: .division)

            ZStack {
                CameraPreviewView(camera: camera, mirrored: false)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    topBar
                        .padding(.top, max(proxy.safeAreaInsets.top, 12))
                        .padding(.horizontal, 16)

                    Spacer()

                    if camera.needsCameraPermissionAction {
                        Button("Open Settings") {
                            camera.openSystemSettings()
                        }
                        .buttonStyle(GuideButtonStyle())
                        .padding(.bottom, 8)
                    }

                    if let message = camera.statusMessage, camera.showsLivePreview || camera.lastCapturedImage != nil {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.black.opacity(0.45), in: Capsule())
                            .padding(.bottom, 8)
                    }

                    poseStrip
                    photographerControls
                        .padding(.bottom, max(proxy.safeAreaInsets.bottom, 12))
                }
                .padding(.leading, reservedLeadingInset(from: divisions + occlusions, in: proxy))
                .padding(.trailing, reservedTrailingInset(from: divisions + occlusions, in: proxy))

                if camera.isShowingCaptureFeedback {
                    Color.white.opacity(0.55)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                    if let image = camera.lastCapturedImage {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 72, height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(.white.opacity(0.8), lineWidth: 1)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                            .padding(.top, proxy.safeAreaInsets.top + 56)
                            .padding(.trailing, 16)
                    }
                }
            }
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { _ in
                // Size comes from the window scene via GeometryReader, never UIScreen.main.bounds.
            }
        }
        .background(Color.black)
        .sheet(isPresented: $isShowingOuterPreview) {
            NavigationStack {
                OuterDuoPreviewAccessoryView(model: model, camera: camera)
                    .navigationTitle("Outer display preview")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { isShowingOuterPreview = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $isShowingSettings) {
            settingsSheet
        }
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Duo Posture Guide")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text(model.selectedPose?.shortCue ?? "Pick a pose for the subject")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                accessoryStatusBadge
            }
            Spacer()
            Button {
                isShowingSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(.black.opacity(0.35), in: Circle())
            }
            .accessibilityLabel("Guide settings")
        }
        .padding(12)
        .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var accessoryStatusBadge: some View {
        Text(accessoryStatusText)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(accessoryStatusColor.opacity(0.85), in: Capsule())
            .accessibilityLabel(accessoryStatusText)
    }

    private var accessoryStatusText: String {
        if !camera.showsLivePreview && !camera.isUsingFallback {
            return "Outer display waiting for camera"
        }
        if model.isAccessoryAvailable {
            return model.isOuterGuideEnabled ? "Outer display on" : "Outer display off"
        }
        return "Outer display unavailable"
    }

    private var accessoryStatusColor: Color {
        if model.isAccessoryAvailable && camera.showsLivePreview && model.isOuterGuideEnabled {
            return Color.green.opacity(0.55)
        }
        return Color.orange.opacity(0.55)
    }

    private var poseStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(model.poses) { pose in
                    Button {
                        model.selectPoseFromStrip(pose)
                    } label: {
                        VStack(spacing: 6) {
                            PoseImageView(pose: pose)
                                .frame(width: 78, height: 104)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(
                                            model.selectedPose?.id == pose.id ? Color.white : Color.white.opacity(0.35),
                                            lineWidth: model.selectedPose?.id == pose.id ? 2 : 1
                                        )
                                }
                            Text(pose.title)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .frame(width: 84, height: 28)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(pose.title)
                    .accessibilityHint("Shows this pose on the outer display")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(.black.opacity(0.32))
    }

    private var photographerControls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Toggle(isOn: $model.isOuterGuideEnabled) {
                    Text("Outer Guide")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .toggleStyle(.switch)
                .disabled(!model.isAccessoryAvailable)
                .opacity(model.isAccessoryAvailable ? 1 : 0.55)

                Spacer()

                Button("Re-show") {
                    model.reShowSelectedPose()
                }
                .buttonStyle(GuideButtonStyle())
                .disabled(model.selectedPose == nil)

                Button("Expand") {
                    model.holdExpanded()
                }
                .buttonStyle(GuideButtonStyle())
                .disabled(model.selectedPose == nil)

                Button("Tuck") {
                    model.tuckNow()
                }
                .buttonStyle(GuideButtonStyle())
                .disabled(model.selectedPose == nil)
            }

            HStack {
                if showsSimulatorOuterPreview {
                    Button("Preview outer display") {
                        isShowingOuterPreview = true
                    }
                    .buttonStyle(GuideButtonStyle())
                }

                Spacer()

                Button {
                    Task { await camera.capturePhoto() }
                } label: {
                    ZStack {
                        Circle()
                            .strokeBorder(.white, lineWidth: 4)
                            .frame(width: 74, height: 74)
                        Circle()
                            .fill(.white)
                            .frame(width: 60, height: 60)
                    }
                }
                .disabled(camera.isCapturing)
                .accessibilityLabel("Shutter")

                Spacer()

                Text(camera.activeCameraName)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 92, alignment: .trailing)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.black.opacity(0.42))
    }

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Toggle("Mirror pose reference", isOn: $model.mirrorPoseReference)
                Text("When on, the subject sees the pose photo mirrored left-for-left, like looking in a mirror.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                LabeledContent("Outer accessory") {
                    Text(model.isAccessoryAvailable ? "Available" : "Unavailable")
                }
                LabeledContent("Camera") {
                    Text(camera.showsLivePreview ? "Live" : camera.previewPlaceholderTitle)
                }
                if camera.needsCameraPermissionAction {
                    Button("Open Settings") {
                        camera.openSystemSettings()
                    }
                }
                LabeledContent("Card state") {
                    Text(model.cardState.rawValue)
                }
            }
            .navigationTitle("Guide settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { isShowingSettings = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func reservedLeadingInset(from regions: [ReservedRegion], in proxy: GeometryProxy) -> CGFloat {
        regions
            .filter { $0.frame.minX < proxy.size.width / 2 }
            .map { max(0, $0.frame.maxX) }
            .max() ?? 0
    }

    private func reservedTrailingInset(from regions: [ReservedRegion], in proxy: GeometryProxy) -> CGFloat {
        regions
            .filter { $0.frame.maxX > proxy.size.width / 2 }
            .map { max(0, proxy.size.width - $0.frame.minX) }
            .max() ?? 0
    }
}

private struct GuideButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(.white.opacity(configuration.isPressed ? 0.28 : 0.16), in: Capsule())
    }
}
