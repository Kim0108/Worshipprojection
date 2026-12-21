import Foundation
internal import Combine

/// Owns the persistent song library. Setlist snapshots are intentionally stored elsewhere.
final class SongLibraryStore: ObservableObject {
    @Published var songs: [Song] = [] {
        didSet { save() }
    }

    private let fileURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("songs_v2.json")

    init() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Song].self, from: data) else { return }
        songs = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(songs) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
