import SwiftUI

struct PoseCardView: View {
    let pose: TravelPose
    let state: PoseCardState
    let mirrorPoseReference: Bool
    let tuckGeneration: Int
    let autoTuckDelay: Duration
    let isHoldingExpanded: Bool
    let expandedAt: Date?
    var namespace: Namespace.ID

    private var cardSize: CGSize {
        switch state {
        case .expanded:
            return CGSize(width: 180, height: 240)
        case .tucked:
            return CGSize(width: 76, height: 102)
        case .hidden:
            return CGSize(width: 76, height: 102)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PoseImageView(pose: pose, mirrored: mirrorPoseReference)
                .frame(width: cardSize.width, height: state == .expanded ? 196 : cardSize.height)
                .clipped()

            if state == .expanded {
                VStack(alignment: .leading, spacing: 6) {
                    Text(pose.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    countdownBar
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.ultraThinMaterial)
            }
        }
        .frame(width: cardSize.width, height: cardSize.height)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: state == .expanded ? 16 : 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: state == .expanded ? 16 : 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.55), lineWidth: 1)
        }
        .matchedGeometryEffect(id: "pose-card", in: namespace)
        .shadow(color: .black.opacity(0.28), radius: 12, y: 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(pose.title)
        .accessibilityHint(state == .tucked ? "Tap to expand the pose card" : "Pose reference")
    }

    @ViewBuilder
    private var countdownBar: some View {
        if isHoldingExpanded {
            Capsule()
                .fill(Color.white.opacity(0.28))
                .frame(height: 3)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { context in
                GeometryReader { proxy in
                    let progress = remainingProgress(at: context.date)
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.22))
                        Capsule()
                            .fill(Color.white.opacity(0.9))
                            .frame(width: max(0, proxy.size.width * progress))
                    }
                }
                .frame(height: 3)
            }
            .id(tuckGeneration)
        }
    }

    private func remainingProgress(at date: Date) -> CGFloat {
        let total = autoTuckDelay.timeInterval
        guard total > 0, let expandedAt else { return isHoldingExpanded ? 1 : 0 }
        let elapsed = date.timeIntervalSince(expandedAt)
        return CGFloat(max(0, min(1, 1 - elapsed / total)))
    }
}

private extension Duration {
    var timeInterval: TimeInterval {
        let components = self.components
        return TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
    }
}
