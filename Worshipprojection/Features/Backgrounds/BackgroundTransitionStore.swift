import Foundation
import SwiftUI
internal import Combine

/// Shares a single background crossfade timeline between the iPad preview and external output.
///
/// The fade is driven by SwiftUI's animation system (`withAnimation` on
/// `progress`), not a 30fps timer: the timer version re-evaluated every
/// observing view ~27 times per fade, including the lyric text layout.
final class BackgroundTransitionStore: ObservableObject {
    @Published private(set) var outgoing: BackgroundItem?
    @Published private(set) var incoming: BackgroundItem?
    @Published private(set) var progress = 1.0

    private var cleanup: DispatchWorkItem?
    private let duration: TimeInterval = 0.9

    func transition(from oldItem: BackgroundItem?, to newItem: BackgroundItem?) {
        guard oldItem?.id != newItem?.id else { return }
        cleanup?.cancel()

        // Start from the fully-outgoing state without animation, then let
        // SwiftUI interpolate opacity on the render server.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            outgoing = oldItem
            incoming = newItem
            progress = 0
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            withAnimation(.easeInOut(duration: self.duration)) {
                self.progress = 1
            }
        }

        let work = DispatchWorkItem { [weak self] in
            self?.outgoing = nil
        }
        cleanup = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}
