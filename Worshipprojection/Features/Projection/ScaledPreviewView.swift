import SwiftUI

struct ScaledPreviewView: View {
    @ObservedObject var manager: LyricManager
    @ObservedObject var backgroundManager: BackgroundManager

    let standardWidth: CGFloat = 1920
    let standardHeight: CGFloat = 1080

    var body: some View {
        GeometryReader { geo in
            let scale = geo.size.width / standardWidth
            LiveDisplayView(manager: manager, backgroundManager: backgroundManager, displayID: .preview)
                .frame(width: standardWidth, height: standardHeight)
                .clipped()
                .scaleEffect(scale, anchor: .topLeading)
        }
        .aspectRatio(16/9, contentMode: .fit)
    }
}
