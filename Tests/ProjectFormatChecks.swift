import Foundation

@main
struct ProjectFormatChecks {
    static func main() throws {
        var song = Song(title: "測試歌曲", rawText: "[主歌]\n第一行\n[副歌]\n第二行")
        song.parseSegments()
        precondition(song.segments.map(\.label) == ["主歌", "副歌"])
        let entry = SetlistEntry(song: song)
        let package = WorshipProjectPackage(
            exportedAt: Date(), songs: [], todaySetlist: [song], todaySetlistEntries: [entry]
        )
        let json = try JSONEncoder().encode(package)
        let decoded = try JSONDecoder().decode(WorshipProjectPackage.self, from: json)
        precondition(decoded.todaySetlistEntries?.first?.sourceSongID == song.id)
        let textDecoded = WorshipProjectPackage.textPackage(from: package.textExport())
        precondition(textDecoded.todaySetlistEntries?.first?.song.rawText == song.rawText)
        precondition(textDecoded.songs.isEmpty)
        let legacy = WorshipProjectPackage.textPackage(from: "## Song: 測試\n\n[主歌]\n內容")
        precondition(legacy.songs.first?.title == "測試")
        print("Project format checks passed")
    }
}
