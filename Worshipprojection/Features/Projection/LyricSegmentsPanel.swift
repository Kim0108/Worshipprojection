import SwiftUI

struct LyricSegmentsPanel: View {
    @ObservedObject var manager: LyricManager
    var segmentColumnCount: Int
    var segmentCardHeight: Double

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("當前歌曲段落選擇")
                    .font(.headline)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: manager.activeStyle.transitionDuration)) {
                        manager.activeLyricContent = ""
                    }
                } label: {
                    Label("清空文字", systemImage: "xmark.circle")
                }
                .buttonStyle(.bordered)
                .disabled(manager.activeLyricContent.isEmpty)
            }
            .padding([.horizontal, .top])

            if let song = manager.selectedSong {
                ScrollView {
                    LazyVGrid(columns: lyricSegmentColumns, spacing: 10) {
                        ForEach(song.segments) { segment in
                            Button {
                                withAnimation(.easeInOut(duration: song.style.transitionDuration)) {
                                    manager.activeStyle = song.style
                                    manager.activeLyricContent = segment.content
                                }
                            } label: {
                                VStack {
                                    Text(segment.label)
                                        .font(.system(size: 18, weight: .bold))
                                    Text(segment.content)
                                        .font(.system(size: 10))
                                        .lineLimit(1)
                                        .opacity(0.7)
                                }
                                .frame(maxWidth: .infinity, minHeight: CGFloat(segmentCardHeight))
                                .background(manager.activeLyricContent == segment.content ? Color.orange : Color.blue)
                                .foregroundColor(.white)
                                .cornerRadius(12)
                                .shadow(radius: manager.activeLyricContent == segment.content ? 5 : 0)
                            }
                        }
                        Button {
                            withAnimation(.easeInOut(duration: manager.activeStyle.transitionDuration)) { manager.activeLyricContent = "" }
                        } label: {
                            Text("清空文字")
                                .frame(maxWidth: .infinity, minHeight: CGFloat(segmentCardHeight))
                                .background(Color.gray.opacity(0.3))
                                .cornerRadius(12)
                        }
                    }
                    .padding()
                    // 底部多留一段，讓最後一排段落能捲到半透明 tab bar 上方，不被蓋住誤觸
                    .padding(.bottom, 72)
                }
            } else {
                ContentUnavailableView("選取歌曲以顯示段落", systemImage: "hand.tap")
            }
        }
    }

    private var lyricSegmentColumns: [GridItem] {
        Array(
            repeating: GridItem(.flexible()),
            count: min(max(segmentColumnCount, 2), 4)
        )
    }


}
