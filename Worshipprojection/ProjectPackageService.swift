import Foundation

/// Converts portable project files and coordinates imports into the library and setlist stores.
final class ProjectPackageService {
    private let songStore: SongLibraryStore
    private let setlistStore: SetlistStore

    init(songStore: SongLibraryStore, setlistStore: SetlistStore) {
        self.songStore = songStore
        self.setlistStore = setlistStore
    }

    func export(format: ProjectExportFormat) -> WorshipProjectDocument {
        let entries = setlistStore.entries
        let package = WorshipProjectPackage(
            exportedAt: Date(),
            songs: songStore.songs,
            todaySetlist: entries.map(\.song),
            todaySetlistEntries: entries,
            songFolders: songStore.folders
        )
        return WorshipProjectDocument(package: package, format: format)
    }

    @discardableResult
    func importPackage(_ package: WorshipProjectPackage) -> Song? {
        var songs = songStore.songs
        var entries = setlistStore.entries
        var importedByOriginalID: [UUID: Song] = [:]

        for song in package.songs {
            if let existing = existingSongMatching(song, in: songs) {
                importedByOriginalID[song.id] = existing
                continue
            }
            let imported = uniqueImportedSong(song, in: songs, entries: entries)
            songs.append(imported)
            importedByOriginalID[song.id] = imported
        }

        if let packageEntries = package.todaySetlistEntries {
            entries.append(contentsOf: packageEntries.map { entry in
                let sourceID = importedByOriginalID[entry.sourceSongID]?.id ?? entry.sourceSongID
                return SetlistEntry(sourceSongID: sourceID, song: entry.song)
            })
        } else if let setlistIDs = package.todaySetlistIDs {
            entries.append(contentsOf: setlistIDs.compactMap { id in
                (importedByOriginalID[id] ?? songs.first(where: { $0.id == id }))
                    .map { SetlistEntry(sourceSongID: $0.id, song: $0) }
            })
        } else {
            entries.append(contentsOf: package.todaySetlist.map { song in
                SetlistEntry(sourceSongID: importedByOriginalID[song.id]?.id ?? song.id, song: song)
            })
        }

        songStore.songs = songs
        if let folders = package.songFolders {
            songStore.importFolders(folders, songIDs: importedByOriginalID.mapValues(\.id))
        }
        setlistStore.entries = entries
        return importedByOriginalID.values.first ?? entries.last?.song ?? songs.first
    }

    @discardableResult
    func importData(_ data: Data, suggestedFilename: String? = nil) throws -> Song? {
        let name = suggestedFilename?.lowercased() ?? ""
        let package: WorshipProjectPackage
        if name.hasSuffix(".txt"), let text = String(data: data, encoding: .utf8) {
            package = WorshipProjectPackage.textPackage(from: text)
        } else if let decoded = try? JSONDecoder().decode(WorshipProjectPackage.self, from: data) {
            package = decoded
        } else if let text = String(data: data, encoding: .utf8) {
            package = WorshipProjectPackage.textPackage(from: text)
        } else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return importPackage(package)
    }

    private func uniqueImportedSong(_ song: Song, in songs: [Song], entries: [SetlistEntry]) -> Song {
        var imported = song
        if songs.contains(where: { $0.id == imported.id || $0.title == imported.title }) ||
            entries.contains(where: { $0.sourceSongID == imported.id }) {
            imported.id = UUID()
        }
        imported.parseSegments()
        return imported
    }

    private func existingSongMatching(_ song: Song, in songs: [Song]) -> Song? {
        songs.first { $0.id == song.id || contentKey($0) == contentKey(song) }
    }

    private func contentKey(_ song: Song) -> String {
        let title = song.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let text = song.rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(title)\u{1F}\(text)"
    }
}
