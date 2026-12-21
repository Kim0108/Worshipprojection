import SwiftUI
import UIKit

struct LiveDisplayView: View {
    @ObservedObject var manager: LyricManager
    @ObservedObject var backgroundManager: BackgroundManager
    @ObservedObject private var backgroundTransition: BackgroundTransitionStore
    let displayID: BackgroundDisplayID
    
    init(manager: LyricManager, backgroundManager: BackgroundManager, displayID: BackgroundDisplayID) {
        self.manager = manager
        self.backgroundManager = backgroundManager
        self.displayID = displayID
        _backgroundTransition = ObservedObject(wrappedValue: backgroundManager.backgroundTransitionStore)
    }

    var body: some View {
        ZStack {
            // 1. 最底層黑布：防止轉場時透出白邊
            Color.black.edgesIgnoringSafeArea(.all)

            if manager.projectionMode == .slides {
                slideDisplay
            } else {
                lyricDisplay
            }
        }
        .clipped() // 確保內容不會溢出邊框
    }

    @ViewBuilder
    private var slideDisplay: some View {
        if let slide = manager.activeSlide,
           let image = UIImage(contentsOfFile: slide.fileURL.path) {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity.animation(.easeInOut(duration: 0.25)))
        }
    }

    private var lyricDisplay: some View {
        ZStack {
            Color.clear
            if let outgoing = backgroundTransition.outgoing {
                BackgroundPlayerView(item: outgoing, displayID: displayID, playbackCoordinator: backgroundManager.backgroundPlaybackCoordinator)
                    .opacity(1 - backgroundTransition.progress)
                    .zIndex(0)
            }
            if let incoming = backgroundTransition.incoming {
                BackgroundPlayerView(item: incoming, displayID: displayID, playbackCoordinator: backgroundManager.backgroundPlaybackCoordinator)
                    .opacity(backgroundTransition.progress)
                    .zIndex(1)
            }
            
            // 4.1 修改後的頂層歌詞內容
            GeometryReader { geo in
                VStack(alignment: .center) { // 修正 1：明確指定垂直容器內部水平置中
                    //Spacer() //這個會讓有東西卡住！
                    
                    Text(manager.activeLyricContent)
                        .id(manager.activeLyricContent)
                        .font(.system(size: geo.size.height * (manager.activeStyle.fontSize / 1000), weight: .bold))
                        .foregroundColor(manager.activeStyle.textColor.asColor)
                        .multilineTextAlignment(.center) // 這是文字「內部的多行對齊」
                    //下面這行新增的！0423
                        .lineSpacing(geo.size.height * (manager.activeStyle.lineSpacing / 1000))
                        .padding(.horizontal, geo.size.width * manager.activeStyle.horizontalPaddingRatio) //
                        //.padding(.bottom, geo.size.height * 0.1)
                        .shadow(color: .black.opacity(0.5), radius: manager.activeStyle.shadowRadius, x: 1, y: 1)
                        .transition(.opacity.animation(.easeInOut(duration: manager.activeStyle.transitionDuration)))
                        // 修正 2：強迫 Text 填滿整個水平寬度，這樣 multilineTextAlignment 才會在寬空間中生效
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                // 修正 3：確保整個 VStack 撐滿 GeometryReader 的所有空間
                .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
            }
            .zIndex(2)
        }
    }
}
