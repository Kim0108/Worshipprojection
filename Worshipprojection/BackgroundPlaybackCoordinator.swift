import Foundation
import AVFoundation
import CoreMedia

enum BackgroundDisplayID: Hashable {
    case preview
    case external
}

/// Uses one player per display layer, but starts and periodically re-aligns paired players.
final class BackgroundPlaybackCoordinator {
    private final class Session {
        let item: BackgroundItem
        var players: [BackgroundDisplayID: AVQueuePlayer] = [:]
        var loopers: [BackgroundDisplayID: AVPlayerLooper] = [:]
        var started: Set<BackgroundDisplayID> = []
        var lastRecovery: [BackgroundDisplayID: Date] = [:]
        init(item: BackgroundItem) { self.item = item }
    }

    private var sessions: [UUID: Session] = [:]
    private var timer: Timer?
    private let syncTolerance: TimeInterval = 0.12

    func attach(_ item: BackgroundItem, display: BackgroundDisplayID) -> AVQueuePlayer? {
        guard item.isVideo else { return nil }
        let session = sessions[item.id] ?? Session(item: item)
        sessions[item.id] = session
        if let existing = session.players[display] { return existing }

        let player = AVQueuePlayer()
        player.isMuted = true
        player.actionAtItemEnd = .none
        player.automaticallyWaitsToMinimizeStalling = false
        let template = AVPlayerItem(url: item.fileURL)
        let looper = AVPlayerLooper(player: player, templateItem: template)
        session.players[display] = player
        session.loopers[display] = looper
        startSyncTimerIfNeeded()
        return player
    }

    func detach(_ item: BackgroundItem, display: BackgroundDisplayID) {
        guard let session = sessions[item.id], let player = session.players.removeValue(forKey: display) else { return }
        player.pause()
        session.loopers[display] = nil
        session.started.remove(display)
        if session.players.isEmpty { sessions[item.id] = nil }
        if sessions.isEmpty { timer?.invalidate(); timer = nil }
    }

    func restart(_ item: BackgroundItem) {
        guard let session = sessions[item.id] else { return }
        let ready = session.players.filter { $0.value.currentItem?.status == .readyToPlay }
        let startTime = hostTime(after: 0.25)
        for (display, player) in ready {
            player.setRate(1, time: .zero, atHostTime: startTime)
            session.started.insert(display)
        }
    }

    private func startSyncTimerIfNeeded() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.synchronizePlayers()
        }
    }

    private func synchronizePlayers() {
        for session in sessions.values {
            for (display, player) in session.players where player.currentItem?.status == .failed {
                if let last = session.lastRecovery[display], Date().timeIntervalSince(last) < 3 { continue }
                session.lastRecovery[display] = Date()
                session.loopers[display]?.disableLooping()
                session.loopers[display] = nil
                player.removeAllItems()
                session.loopers[display] = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: session.item.fileURL))
                session.started.remove(display)
            }
            let ready = session.players.reduce(into: [BackgroundDisplayID: AVQueuePlayer]()) { result, pair in
                if pair.value.currentItem?.status == .readyToPlay { result[pair.key] = pair.value }
            }
            guard !ready.isEmpty else { continue }
            let masterDisplay: BackgroundDisplayID
            if let external = ready[.external], session.started.contains(.external), external.rate > 0 {
                masterDisplay = .external
            } else if let running = ready.first(where: { session.started.contains($0.key) && $0.value.rate > 0 }) {
                masterDisplay = running.key
            } else if let started = ready.keys.first(where: { session.started.contains($0) }) {
                masterDisplay = started
            } else {
                masterDisplay = ready[.external] != nil ? .external : ready.keys.first!
            }
            let master = ready[masterDisplay]!

            if session.started.contains(masterDisplay), master.rate == 0 {
                master.setRate(1, time: master.currentTime(), atHostTime: hostTime(after: 0.1))
            }

            if session.started.isEmpty {
                guard ready.count == session.players.count else { continue }
                let startTime = hostTime(after: 0.25)
                for (display, player) in ready {
                    player.setRate(1, time: .zero, atHostTime: startTime)
                    session.started.insert(display)
                }
                continue
            }

            for (display, player) in ready where display != masterDisplay {
                guard session.started.contains(display) else {
                    player.setRate(1, time: master.currentTime(), atHostTime: hostTime(after: 0.05))
                    session.started.insert(display)
                    continue
                }
                if master.rate == 0 {
                    player.pause()
                    continue
                }
                let drift = abs(CMTimeGetSeconds(player.currentTime() - master.currentTime()))
                if player.rate == 0 || drift > syncTolerance {
                    player.setRate(1, time: master.currentTime(), atHostTime: hostTime(after: 0.05))
                }
            }
        }
    }

    private func hostTime(after delay: TimeInterval) -> CMTime {
        let clock = CMClockGetHostTimeClock()
        let now = CMClockGetTime(clock)
        return CMTimeAdd(now, CMTime(seconds: delay, preferredTimescale: 600))
    }
}
