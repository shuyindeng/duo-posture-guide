import SwiftUI

struct OuterDuoPreviewAccessoryView: View {
    @Bindable var model: PoseGuideSessionModel
    @Bindable var camera: CameraSessionManager

    @Namespace private var cardNamespace
    @State private var dragOffset: CGSize = .zero

    private let safeInset: CGFloat = 16
    private let gripClearance: CGFloat = 28

    var body: some View {
        GeometryReader { proxy in
            let placement = CardPlacement.bottomLeading(
                in: proxy,
                safeInset: safeInset,
                gripClearance: gripClearance
            )

            ZStack(alignment: .bottomLeading) {
                CameraPreviewView(camera: camera, mirrored: true)
                    .ignoresSafeArea()

                if model.isOuterGuideEnabled, let pose = model.selectedPose, model.cardState != .hidden {
                    poseCard(pose: pose, placement: placement)
                        .padding(.leading, placement.leading)
                        .padding(.bottom, placement.bottom)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.cardState)
            .animation(.easeOut(duration: 0.2), value: model.cardState == .hidden)
        }
        .background(Color.black)
        .statusBarHidden(true)
    }

    @ViewBuilder
    private func poseCard(pose: TravelPose, placement: CardPlacement) -> some View {
        PoseCardView(
            pose: pose,
            state: model.cardState,
            mirrorPoseReference: model.mirrorPoseReference,
            tuckGeneration: model.tuckGeneration,
            autoTuckDelay: model.autoTuckDelay,
            isHoldingExpanded: model.isHoldingExpanded,
            expandedAt: model.expandedAt,
            namespace: cardNamespace
        )
        .offset(dragOffset)
        .contentShape(Rectangle())
        .onTapGesture {
            model.toggleTuck()
        }
        .gesture(hideSwipeGesture(placement: placement))
        .accessibilityAddTraits(.isButton)
    }

    private func hideSwipeGesture(placement: CardPlacement) -> some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                dragOffset = value.translation
            }
            .onEnded { value in
                let towardLeading = value.translation.width < -28
                let towardBottom = value.translation.height > 28
                withAnimation(.easeOut(duration: 0.2)) {
                    dragOffset = .zero
                }
                if towardLeading || towardBottom {
                    model.hideCard()
                }
            }
    }
}

struct CardPlacement: Equatable {
    var leading: CGFloat
    var bottom: CGFloat

    static func bottomLeading(
        in proxy: GeometryProxy,
        safeInset: CGFloat,
        gripClearance: CGFloat
    ) -> CardPlacement {
        var leading = max(proxy.safeAreaInsets.leading + safeInset, gripClearance)
        var bottom = proxy.safeAreaInsets.bottom + safeInset

        let occlusions = proxy.reservedRegions(kind: .occlusion)
        let divisions = proxy.reservedRegions(kind: .division)
        let cardWidth: CGFloat = 180
        let cardHeight: CGFloat = 240

        for region in occlusions + divisions {
            let cardRect = CGRect(
                x: leading,
                y: proxy.size.height - bottom - cardHeight,
                width: cardWidth,
                height: cardHeight
            )
            if cardRect.intersects(region.frame) {
                if region.frame.minX < proxy.size.width / 2 {
                    leading = max(leading, region.frame.maxX + safeInset)
                }
                if region.frame.maxY > proxy.size.height / 2 {
                    bottom = max(bottom, proxy.size.height - region.frame.minY + safeInset)
                }
            }
        }

        leading = min(leading, max(gripClearance, proxy.size.width - cardWidth - gripClearance))
        return CardPlacement(leading: leading, bottom: bottom)
    }
}
