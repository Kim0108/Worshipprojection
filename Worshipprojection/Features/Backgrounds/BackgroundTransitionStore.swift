import Foundation
internal import Combine

/// Shares a single background crossfade timeline between the iPad preview and external output.
final class BackgroundTransitionStore: ObservableObject {
    @Published private(set) var outgoing: BackgroundItem?
    @Published private(set) var incoming: BackgroundItem?
    @Published private(set) var progress = 1.0

    private var timer: Timer?
    private var startedAt: Date?
    private let duration: TimeInterval = 0.9

    func transition(from oldItem: BackgroundItem?, to newItem: BackgroundItem?) {
        guard oldItem?.id != newItem?.id else { return }
        timer?.invalidate()
        outgoing = oldItem
        incoming = newItem
        progress = 0
        startedAt = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.advance()
        }
    }

    private func advance() {
        guard let startedAt else { return }
        progress = min(1, Date().timeIntervalSince(startedAt) / duration)
        if progress >= 1 {
            timer?.invalidate()
            timer = nil
            outgoing = nil
            self.startedAt = nil
        }
    }
}
