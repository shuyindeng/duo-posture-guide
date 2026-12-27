import Foundation
import UIKit

struct TravelPose: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: String
    let title: String
    let shortCue: String
    let asset: String
    var aspectRatio: String?
    var dimensions: PoseDimensions?

    var imageName: String {
        let filename = (asset as NSString).lastPathComponent
        return (filename as NSString).deletingPathExtension
    }

    func loadImage(in bundle: Bundle = .main) -> UIImage? {
        if let catalogImage = UIImage(named: imageName, in: bundle, compatibleWith: nil) {
            return catalogImage
        }

        let nsAsset = asset as NSString
        let subdirectory = nsAsset.deletingLastPathComponent
        let resource = (nsAsset.lastPathComponent as NSString).deletingPathExtension
        let ext = (nsAsset.lastPathComponent as NSString).pathExtension

        if !subdirectory.isEmpty,
           let url = bundle.url(forResource: resource, withExtension: ext, subdirectory: subdirectory),
           let image = UIImage(contentsOfFile: url.path) {
            return image
        }

        if let url = bundle.url(forResource: resource, withExtension: ext),
           let image = UIImage(contentsOfFile: url.path) {
            return image
        }

        return nil
    }
}

struct PoseDimensions: Codable, Equatable, Hashable, Sendable {
    let width: Int
    let height: Int
}

struct PoseCatalog: Codable, Equatable, Sendable {
    let scenario: String
    let defaultAutoTuckSeconds: Double
    let mirrorPoseReference: Bool
    let poses: [TravelPose]
}

enum PoseCatalogLoader {
    static let resourceName = "poses"
    static let resourceExtension = "json"

    static func load(from bundle: Bundle = .main) throws -> PoseCatalog {
        guard let url = bundle.url(forResource: resourceName, withExtension: resourceExtension) else {
            throw PoseCatalogError.missingResource
        }
        let data = try Data(contentsOf: url)
        return try decode(data)
    }

    static func decode(_ data: Data) throws -> PoseCatalog {
        let catalog = try JSONDecoder().decode(PoseCatalog.self, from: data)
        guard !catalog.poses.isEmpty else {
            throw PoseCatalogError.emptyCatalog
        }
        return catalog
    }
}

enum PoseCatalogError: Error, Equatable {
    case missingResource
    case emptyCatalog
}
