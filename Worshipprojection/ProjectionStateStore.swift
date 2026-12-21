import SwiftUI
import Combine

/// Owns the content and presentation state currently shown on the external display.
final class ProjectionStateStore: ObservableObject {
    @Published var projectionMode: ProjectionMode = .lyricsWithBackground
    @Published var isSlideBlackout = false
    @Published var activeStyle: TextSettings = TextSettings() { didSet { publishIfLocalChange() } }
    @Published var activeLyricContent = "" { didSet { publishIfLocalChange() } }
    @Published var selectedBackground: BackgroundItem? {
        didSet {
            if selectedBackground == nil { previousBackground = nil }
            else if let oldValue, oldValue.id != selectedBackground?.id { previousBackground = oldValue }
            if oldValue?.id != selectedBackground?.id { onBackgroundChanged?(oldValue, selectedBackground) }
        }
    }
    @Published var previousBackground: BackgroundItem?

    var onStateChanged: ((LiveSyncState) -> Void)?
    var onBackgroundChanged: ((BackgroundItem?, BackgroundItem?) -> Void)?
    private var applyingRemoteState = false

    func applyRemote(_ state: LiveSyncState) {
        applyingRemoteState = true
        activeStyle = state.style
        activeLyricContent = state.lyric
        applyingRemoteState = false
    }

    private func publishIfLocalChange() {
        guard !applyingRemoteState else { return }
        onStateChanged?(LiveSyncState(lyric: activeLyricContent, style: activeStyle))
    }
}
