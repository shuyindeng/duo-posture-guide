import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class PoseGuideSessionModel {
    var poses: [TravelPose]
    var selectedPose: TravelPose?
    var cardState: PoseCardState = .hidden
    var isOuterGuideEnabled: Bool = true
    var isAccessoryAvailable: Bool = false
    var mirrorPoseReference: Bool = true
    var isHoldingExpanded: Bool = false
    var tuckGeneration: Int = 0
    var expandedAt: Date?

    var autoTuckDelay: Duration

    private var tuckTask: Task<Void, Never>?

    init(
        poses: [TravelPose],
        autoTuckDelay: Duration = .seconds(2.5),
        mirrorPoseReference: Bool = true
    ) {
        self.poses = poses
        self.autoTuckDelay = autoTuckDelay
        self.mirrorPoseReference = mirrorPoseReference
    }

    convenience init(catalog: PoseCatalog) {
        self.init(
            poses: catalog.poses,
            autoTuckDelay: .milliseconds(Int((catalog.defaultAutoTuckSeconds * 1000).rounded())),
            mirrorPoseReference: catalog.mirrorPoseReference
        )
    }

    func selectPoseFromStrip(_ pose: TravelPose) {
        if selectedPose?.id == pose.id {
            reShowSelectedPose()
        } else {
            pushPose(pose)
        }
    }

    func pushPose(_ pose: TravelPose) {
        selectedPose = pose
        isOuterGuideEnabled = true
        expandAndScheduleTuck()
    }

    func reShowSelectedPose() {
        guard selectedPose != nil else { return }
        isOuterGuideEnabled = true
        expandAndScheduleTuck()
    }

    func expandAndScheduleTuck() {
        tuckTask?.cancel()
        isHoldingExpanded = false
        expandedAt = Date()
        tuckGeneration += 1
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            cardState = .expanded
        }
        let delay = autoTuckDelay
        tuckTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                if self.cardState == .expanded, !self.isHoldingExpanded {
                    self.cardState = .tucked
                    self.expandedAt = nil
                }
            }
        }
    }

    func holdExpanded() {
        guard selectedPose != nil else { return }
        tuckTask?.cancel()
        isHoldingExpanded = true
        expandedAt = nil
        isOuterGuideEnabled = true
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            cardState = .expanded
        }
    }

    func tuckNow() {
        tuckTask?.cancel()
        isHoldingExpanded = false
        expandedAt = nil
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            cardState = selectedPose == nil ? .hidden : .tucked
        }
    }

    func toggleTuck() {
        tuckTask?.cancel()
        if cardState == .expanded {
            isHoldingExpanded = false
            expandedAt = nil
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                cardState = .tucked
            }
        } else {
            expandAndScheduleTuck()
        }
    }

    func hideCard() {
        tuckTask?.cancel()
        isHoldingExpanded = false
        expandedAt = nil
        withAnimation(.easeOut(duration: 0.2)) {
            cardState = .hidden
        }
    }

    func setAccessoryAvailable(_ available: Bool) {
        isAccessoryAvailable = available
    }

    func setMirrorPoseReference(_ mirrored: Bool) {
        mirrorPoseReference = mirrored
    }

    func cancelPendingTuck() {
        tuckTask?.cancel()
        tuckTask = nil
    }
}
