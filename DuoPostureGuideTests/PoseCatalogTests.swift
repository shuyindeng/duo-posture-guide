import Foundation
import Testing
import UIKit
@testable import DuoPostureGuide

@Suite("Pose catalog")
struct PoseCatalogTests {
    private var appBundle: Bundle {
        Bundle(for: PoseGuideSessionModel.self)
    }

    @Test("poses.json decodes the four solo full-body travel poses")
    func decodeCatalog() throws {
        let catalog = try PoseCatalogLoader.load(from: appBundle)

        #expect(catalog.scenario == "solo-full-body-travel")
        #expect(catalog.defaultAutoTuckSeconds == 2.5)
        #expect(catalog.mirrorPoseReference)
        #expect(catalog.poses.map(\.id) == ["walk-away", "railing-lean", "angle-stance", "steps-seated"])
        #expect(catalog.poses.map(\.title) == [
            "Over-the-shoulder walk",
            "Casual railing lean",
            "45-degree stance",
            "Seated steps"
        ])
    }

    @Test("each pose image exists in the asset catalog or bundled resources")
    func poseAssetsExist() throws {
        let catalog = try PoseCatalogLoader.load(from: appBundle)

        for pose in catalog.poses {
            let image = pose.loadImage(in: appBundle)
            #expect(image != nil, "Missing image for \(pose.id)")
            #expect(image?.size.width == 864)
            #expect(image?.size.height == 1152)
        }
    }

    @Test("bundled PNG resources are present beside poses.json")
    func bundledResourceFilesExist() throws {
        #expect(appBundle.url(forResource: "poses", withExtension: "json") != nil)

        for name in ["walk-away", "railing-lean", "angle-stance", "steps-seated"] {
            let url = appBundle.url(forResource: name, withExtension: "png", subdirectory: "assets")
            #expect(url != nil, "Missing bundled resource assets/\(name).png")
        }
    }
}
