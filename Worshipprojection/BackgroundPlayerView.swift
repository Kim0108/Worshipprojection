import SwiftUI
import AVKit
import UIKit
internal import Combine

struct BackgroundPlayerView: View {
    let item: BackgroundItem
    let displayID: BackgroundDisplayID
    let playbackCoordinator: BackgroundPlaybackCoordinator
    @State private var player: AVQueuePlayer?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // 底色：防止切換瞬間出現白色閃爍
                Color.black.ignoresSafeArea()
                
                if item.isVideo {
                        // 💡 關鍵修正：使用自定義的純淨播放器，取代會導致 AirPlay 閃退的 VideoPlayer
                        CustomVideoPlayerView(player: player)
                            .aspectRatio(contentMode: .fill)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                            .onAppear {
                                player = playbackCoordinator.attach(item, display: displayID)
                            }
                } else {
                        // 圖片顯示層
                        if let data = try? Data(contentsOf: item.fileURL),
                           let uiImage = UIImage(data: data) {
                            Image(uiImage: uiImage)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: geo.size.width, height: geo.size.height)
                                .clipped()
                                .transition(.opacity.animation(.easeInOut(duration: 0.5)))
                        } else {
                            Text("圖片載入失敗")
                                .foregroundColor(.gray)
                        }
                }
            }
        }
        .onChange(of: item) { oldItem, newItem in
            playbackCoordinator.detach(oldItem, display: displayID)
            player = playbackCoordinator.attach(newItem, display: displayID)
        }
        .onDisappear {
            playbackCoordinator.detach(item, display: displayID)
        }
    }
}

// MARK: - 自定義無 UI 影片播放層 (UIViewRepresentable)
// 這是解決 AirPlay 閃退的核心：剝離所有蘋果系統預設的影片控制介面
struct CustomVideoPlayerView: UIViewRepresentable {
    var player: AVPlayer?
    
    func makeUIView(context: Context) -> UIView {
        let view = PlayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        return view
    }
    
    func updateUIView(_ uiView: UIView, context: Context) {
        guard let playerUIView = uiView as? PlayerUIView else { return }
        playerUIView.playerLayer.player = player
    }
}

class PlayerUIView: UIView {
    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }
    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }
}
