import Foundation
internal import Combine

/// Owns the persistent song library. Setlist snapshots are intentionally stored elsewhere.
final class SongLibraryStore: ObservableObject {
    @Published var songs: [Song] = [] {
        didSet {
            save()
            let validIDs = Set(songs.map(\.id))
            let cleaned = folders.map { folder in
                var folder = folder
                folder.songIDs.removeAll { !validIDs.contains($0) }
                return folder
            }
            if cleaned != folders { folders = cleaned }
        }
    }
    @Published private(set) var folders: [SongLibraryFolder] = [] {
        didSet { saveFolders() }
    }

    private let fileURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("songs_v2.json")
    private var foldersURL: URL { fileURL.deletingLastPathComponent().appendingPathComponent("song_folders_v1.json") }

    init() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([Song].self, from: data) { songs = decoded }
        if let data = try? Data(contentsOf: foldersURL),
           let decoded = try? JSONDecoder().decode([SongLibraryFolder].self, from: data) { folders = decoded }
    }

    func song(withID id: UUID) -> Song? {
        songs.first { $0.id == id }
    }

    func updateExisting(_ song: Song, sourceID: UUID) {
        guard let index = songs.firstIndex(where: { $0.id == sourceID }) else { return }
        var updated = song
        updated.id = sourceID
        songs[index] = updated
    }

    func createFolder(named name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        folders.append(SongLibraryFolder(name: name))
    }

    func renameFolder(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].name = name
    }

    func deleteFolder(_ id: UUID) {
        folders.removeAll { $0.id == id }
    }

    func moveSongs(_ ids: Set<UUID>, to folderID: UUID?) {
        guard folderID == nil || folders.contains(where: { $0.id == folderID }) else { return }
        let validIDs = ids.intersection(songs.map(\.id))
        var updated = folders
        for index in updated.indices { updated[index].songIDs.removeAll { validIDs.contains($0) } }
        if let folderID, let index = updated.firstIndex(where: { $0.id == folderID }) {
            updated[index].songIDs.append(contentsOf: songs.filter { validIDs.contains($0.id) }.map(\.id))
        }
        folders = updated
    }

    func importFolders(_ imported: [SongLibraryFolder], songIDs: [UUID: UUID]) {
        var updated = folders
        var assigned = Set(updated.flatMap(\.songIDs))
        for folder in imported {
            let ids = folder.songIDs.compactMap { songIDs[$0] }.filter { assigned.insert($0).inserted }
            if let index = updated.firstIndex(where: { $0.id == folder.id }) {
                updated[index].songIDs.append(contentsOf: ids)
            } else {
                updated.append(SongLibraryFolder(id: folder.id, name: folder.name, songIDs: ids))
            }
        }
        folders = updated
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(songs) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private func saveFolders() {
        guard let data = try? JSONEncoder().encode(folders) else { return }
        try? data.write(to: foldersURL, options: .atomic)
    }
}
