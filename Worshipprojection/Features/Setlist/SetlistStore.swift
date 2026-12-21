import Foundation
import SwiftUI
internal import Combine

/// Owns today's ordered song snapshots, including entries whose library source was deleted.
final class SetlistStore: ObservableObject {
    @Published var entries: [SetlistEntry] = [] {
        didSet { save() }
    }

    private let currentURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("setlist_v3.json")
    private let legacyURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("setlist_v2.json")

    init() {
        if let data = try? Data(contentsOf: currentURL),
           let decoded = try? JSONDecoder().decode([SetlistEntry].self, from: data) {
            entries = decoded
            return
        }
        guard let data = try? Data(contentsOf: legacyURL),
              let legacySongs = try? JSONDecoder().decode([Song].self, from: data) else { return }
        entries = legacySongs.map(SetlistEntry.init(song:))
    }

    func append(_ song: Song) {
        entries.append(SetlistEntry(song: song))
    }

    func remove(at offsets: IndexSet) {
        entries.remove(atOffsets: offsets)
    }

    func remove(withIDs ids: Set<UUID>) {
        entries.removeAll { ids.contains($0.id) }
    }

    func move(from source: IndexSet, to destination: Int) {
        entries.move(fromOffsets: source, toOffset: destination)
    }

    func clear() {
        entries.removeAll()
    }

    func updateSnapshots(sourceSongID: UUID, with song: Song) {
        guard entries.contains(where: { $0.sourceSongID == sourceSongID }) else { return }
        entries = entries.map { entry in
            guard entry.sourceSongID == sourceSongID else { return entry }
            var updated = entry
            updated.song = song
            return updated
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: currentURL, options: .atomic)
    }
}
