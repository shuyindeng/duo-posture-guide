import SwiftUI

@main
struct DuoPostureGuideApp: App {
    var body: some Scene {
        WindowGroup {
            Group {
                if let catalog = try? PoseCatalogLoader.load() {
                    CameraRootView(catalog: catalog)
                } else {
                    ContentUnavailableView(
                        "Poses unavailable",
                        systemImage: "figure.stand",
                        description: Text("poses.json could not be loaded from the app bundle.")
                    )
                }
            }
        }
    }
}
