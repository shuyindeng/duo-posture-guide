import Foundation
import Testing
@testable import DuoPostureGuide

@Suite("PoseGuideSessionModel")
@MainActor
struct PoseGuideSessionModelTests {
    private func makeModel(delay: Duration = .milliseconds(80)) throws -> PoseGuideSessionModel {
        let catalog = try PoseCatalogLoader.load(from: Bundle(for: PoseGuideSessionModel.self))
        return PoseGuideSessionModel(
            poses: catalog.poses,
            autoTuckDelay: delay,
            mirrorPoseReference: catalog.mirrorPoseReference
        )
    }

    @Test("pushPose selects the pose, enables the outer guide, and expands the card")
    func pushPoseExpandsCard() throws {
        let model = try makeModel()
        let pose = try #require(model.poses.first)

        model.pushPose(pose)

        #expect(model.selectedPose == pose)
        #expect(model.isOuterGuideEnabled)
        #expect(model.cardState == .expanded)
        #expect(model.isHoldingExpanded == false)
    }

    @Test("expanded card auto-tucks after the configured delay")
    func autoTuckAfterDelay() async throws {
        let model = try makeModel(delay: .milliseconds(120))
        let pose = try #require(model.poses.first)

        model.pushPose(pose)
        #expect(model.cardState == .expanded)

        try await Task.sleep(for: .milliseconds(220))
        #expect(model.cardState == .tucked)
    }

    @Test("re-selecting the current pose resets the auto-tuck timer")
    func reselectResetsTimer() async throws {
        let model = try makeModel(delay: .milliseconds(180))
        let pose = try #require(model.poses.first)

        model.pushPose(pose)
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.cardState == .expanded)

        model.selectPoseFromStrip(pose)
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.cardState == .expanded)

        try await Task.sleep(for: .milliseconds(160))
        #expect(model.cardState == .tucked)
    }

    @Test("toggleTuck collapses an expanded card and re-expands a tucked card")
    func toggleTuckSwitchesStates() throws {
        let model = try makeModel(delay: .seconds(5))
        let pose = try #require(model.poses.first)

        model.pushPose(pose)
        #expect(model.cardState == .expanded)

        model.toggleTuck()
        #expect(model.cardState == .tucked)

        model.toggleTuck()
        #expect(model.cardState == .expanded)
    }

    @Test("hideCard fades the card out and cancels auto-tuck")
    func hideCardClearsCard() async throws {
        let model = try makeModel(delay: .milliseconds(80))
        let pose = try #require(model.poses.first)

        model.pushPose(pose)
        model.hideCard()
        #expect(model.cardState == .hidden)

        try await Task.sleep(for: .milliseconds(160))
        #expect(model.cardState == .hidden)
        #expect(model.selectedPose == pose)
    }

    @Test("mirrorPoseReference defaults to true and can be toggled")
    func mirrorPoseReferenceToggle() throws {
        let model = try makeModel()
        #expect(model.mirrorPoseReference)

        model.setMirrorPoseReference(false)
        #expect(model.mirrorPoseReference == false)

        model.mirrorPoseReference = true
        #expect(model.mirrorPoseReference)
    }

    @Test("availability changes update the model without resetting the outer guide preference")
    func availabilityDoesNotResetPreference() throws {
        let model = try makeModel()
        model.isOuterGuideEnabled = true

        model.setAccessoryAvailable(true)
        #expect(model.isAccessoryAvailable)

        model.setAccessoryAvailable(false)
        #expect(model.isAccessoryAvailable == false)
        #expect(model.isOuterGuideEnabled)
    }

    @Test("manual expand holds the card open past the auto-tuck delay")
    func holdExpandedSkipsAutoTuck() async throws {
        let model = try makeModel(delay: .milliseconds(80))
        let pose = try #require(model.poses.first)

        model.pushPose(pose)
        model.holdExpanded()
        #expect(model.cardState == .expanded)
        #expect(model.isHoldingExpanded)

        try await Task.sleep(for: .milliseconds(160))
        #expect(model.cardState == .expanded)
    }
}
