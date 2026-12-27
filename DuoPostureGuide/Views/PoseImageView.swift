import SwiftUI
import UIKit

struct PoseImageView: View {
    let pose: TravelPose
    var mirrored: Bool = false

    var body: some View {
        Group {
            if let image = pose.loadImage() {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.black.opacity(0.35)
                    Text(pose.title)
                        .font(.caption)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(8)
                }
            }
        }
        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
        .clipped()
    }
}
