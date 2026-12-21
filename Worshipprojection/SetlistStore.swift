import Foundation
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

    private func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: currentURL, options: .atomic)
    }
}
