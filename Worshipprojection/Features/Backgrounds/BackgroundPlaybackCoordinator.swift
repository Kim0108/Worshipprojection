import Foundation
import AVFoundation

enum BackgroundDisplayID: Hashable {
    case preview
    case external
}

/// One player per background video, shared by every display.
///
/// Each display view owns its own `AVPlayerLayer`; attaching the same
/// `AVPlayer` to two layers decodes once and shows the identical frame
/// on both, so preview and external output cannot drift apart. This
/// replaces the previous two-player design, which needed a 0.25s timer
/// to re-align two independent player clocks (and decoded the video
/// twice, doubling heat and battery use).
final class BackgroundPlaybackCoordinator {
    private final class Session {
        let item: BackgroundItem
        let player: AVQueuePlayer
        var looper: AVPlayerLooper?
        var displays: Set<BackgroundDisplayID> = []
        var recoveryObserver: NSObjectProtocol?

        init(item: BackgroundItem) {
            self.item = item
            let player = AVQueuePlayer()
            player.isMuted = true
            player.actionAtItemEnd = .none
            player.automaticallyWaitsToMinimizeStalling = false
            self.player = player
            self.looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: item.fileURL))
        }
    }

    private var sessions: [UUID: Session] = [:]

    /// Returns the shared player for this background; the caller puts it
    /// in its own `AVPlayerLayer`. Playback starts as soon as any
    /// display attaches.
    func attach(_ item: BackgroundItem, display: BackgroundDisplayID) -> AVQueuePlayer? {
        guard item.isVideo else { return nil }
        let session = sessions[item.id] ?? makeSession(for: item)
        session.displays.insert(display)
        if session.player.rate == 0 {
            session.player.play()
        }
        return session.player
    }

    /// Detaches one display. The player keeps running while another
    /// display (e.g. the external screen) is still attached, and is
    /// torn down only when the last display goes away — so plugging or
    /// unplugging HDMI never restarts the background.
    func detach(_ item: BackgroundItem, display: BackgroundDisplayID) {
        guard let session = sessions[item.id] else { return }
        session.displays.remove(display)
        guard session.displays.isEmpty else { return }
        session.player.pause()
        session.looper?.disableLooping()
        session.looper = nil
        if let observer = session.recoveryObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        sessions[item.id] = nil
    }

    func restart(_ item: BackgroundItem) {
        guard let session = sessions[item.id] else { return }
        session.player.seek(to: .zero)
        session.player.play()
    }

    private func makeSession(for item: BackgroundItem) -> Session {
        let session = Session(item: item)
        sessions[item.id] = session
        // Recover from a failed item (e.g. file replaced mid-service) by
        // rebuilding the looper, instead of polling player status.
        session.recoveryObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.failedToPlayToEndTimeNotification,
            object: nil,
            queue: .main
        ) { [weak self, weak session] note in
            guard let self, let session,
                  self.sessions[item.id] === session,
                  let failed = note.object as? AVPlayerItem,
                  session.player.items().contains(failed) else { return }
            session.looper?.disableLooping()
            session.player.removeAllItems()
            session.looper = AVPlayerLooper(player: session.player,
                                            templateItem: AVPlayerItem(url: item.fileURL))
            session.player.play()
        }
        return session
    }
}
