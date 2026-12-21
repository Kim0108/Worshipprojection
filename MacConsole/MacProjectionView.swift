import SwiftUI
import AppKit
import AVFoundation

struct MacProjectionView: View {
    @ObservedObject var console: MacConsoleModel
    let display: BackgroundDisplayID

    var body: some View {
        GeometryReader { geometry in
            let width = min(geometry.size.width, geometry.size.height * 16 / 9)
            let height = width * 9 / 16
            ZStack {
                Color.black
                if !console.blackout {
                    content
                        .frame(width: width, height: height)
                        .clipped()
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .animation(.easeInOut(duration: 0.25), value: console.activeSlide?.id)
    }

    @ViewBuilder private var content: some View {
        if console.mode == .slides {
            if let slide = console.activeSlide, let image = NSImage(contentsOf: slide.fileURL) {
                Image(nsImage: image).resizable().scaledToFit()
                    .id(slide.id)
                    .transition(.opacity.animation(.easeInOut(duration: 0.25)))
            }
        } else {
            GeometryReader { geo in
                let style = console.liveStyle
                ZStack {
                    Color.black
                    if let item = console.transition.outgoing {
                        MacMediaLayer(item: item, playback: console.playback, display: display)
                            .opacity(1 - console.transition.progress)
                    }
                    if let item = console.transition.incoming {
                        MacMediaLayer(item: item, playback: console.playback, display: display)
                            .opacity(console.transition.progress)
                    }
                    Color.black.opacity(style.backgroundDimOpacity)
                    Text(console.liveText)
                        .font(.system(size: geo.size.height * style.fontSize / 1000, weight: .bold))
                        .foregroundStyle(style.textColor.asColor)
                        .multilineTextAlignment(style.horizontalAlignment.textAlignment)
                        .lineSpacing(geo.size.height * style.lineSpacing / 1000)
                        .shadow(color: .black.opacity(0.5), radius: style.shadowRadius, x: 1, y: 1)
                        .padding(.horizontal, geo.size.width * style.horizontalPaddingRatio)
                        .frame(maxWidth: .infinity, alignment: style.horizontalAlignment.frameAlignment)
                        .position(x: geo.size.width / 2, y: geo.size.height * style.verticalPosition)
                        .id(console.liveText)
                        .transition(.opacity)
                }
                .animation(.easeInOut(duration: style.transitionDuration), value: console.liveText)
            }
        }
    }
}

private struct MacMediaLayer: View {
    let item: BackgroundItem
    let playback: BackgroundPlaybackCoordinator
    let display: BackgroundDisplayID
    @State private var player: AVQueuePlayer?

    var body: some View {
        GeometryReader { geo in
            Group {
                if item.isVideo {
                    if let player { MacPlayerLayer(player: player) }
                } else if let image = NSImage(contentsOf: item.fileURL) {
                    Image(nsImage: image).resizable().scaledToFill()
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .onAppear { if item.isVideo { player = playback.attach(item, display: display) } }
        .onDisappear {
            if item.isVideo { playback.detach(item, display: display) }
            player = nil
        }
    }
}

private struct MacPlayerLayer: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.wantsLayer = true
        view.layer = AVPlayerLayer(player: player)
        (view.layer as? AVPlayerLayer)?.videoGravity = .resizeAspectFill
        return view
    }

    func updateNSView(_ view: PlayerView, context: Context) {
        (view.layer as? AVPlayerLayer)?.player = player
    }

    final class PlayerView: NSView {}
}
