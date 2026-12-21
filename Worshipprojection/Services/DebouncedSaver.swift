import Foundation

/// Coalesces rapid model changes into one JSON write, off the main thread.
///
/// Stores previously encoded and wrote their whole collection
/// synchronously in `didSet`, so every keystroke-level change paid a
/// full encode + atomic write on the main thread. Now the latest value
/// wins and is written ~0.5s after changes stop.
final class DebouncedSaver<Value: Encodable> {
    private let url: URL
    private let delay: TimeInterval
    private let queue = DispatchQueue(label: "worshipprojection.saver", qos: .utility)
    private var pending: DispatchWorkItem?

    init(url: URL, delay: TimeInterval = 0.5) {
        self.url = url
        self.delay = delay
    }

    func schedule(_ value: Value) {
        pending?.cancel()
        let url = self.url
        let work = DispatchWorkItem {
            guard let data = try? JSONEncoder().encode(value) else { return }
            try? data.write(to: url, options: .atomic)
        }
        pending = work
        queue.asyncAfter(deadline: .now() + delay, execute: work)
    }
}
