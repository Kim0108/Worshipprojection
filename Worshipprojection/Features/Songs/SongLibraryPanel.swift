import SwiftUI
import UIKit

private struct SongListRowItem: Identifiable {
    let id: UUID
    let sourceSongID: UUID
    let song: Song
}

enum SongFolderFilter: Hashable {
    case all, unfiled, folder(UUID)
}

struct SongLibraryPanel: View {
    @ObservedObject var manager: LyricManager
    @Binding var songFolderFilter: SongFolderFilter
    var onEdit: (Song, Bool, UUID) -> Void

    @State private var showingClearSetlistConfirmation = false
    @State private var selectedSongIDs = Set<UUID>()
    @State private var isSelectingSongs = false
    @State private var isReorderingSetlist = false
    @State private var showingSongFolders = false

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text(manager.currentCategory == .all ? "所有歌曲" : "今日流程")
                    .font(.headline)
                    // 切換分類時標題直接換字，不跟著列表動畫淡化，避免新舊標題重疊殘影
                    .animation(nil, value: manager.currentCategory)
                Spacer()
                if manager.currentCategory == .today && !manager.todaySetlistEntries.isEmpty {
                    Button(isReorderingSetlist ? "完成" : "排序") {
                        isReorderingSetlist.toggle()
                        isSelectingSongs = false
                        selectedSongIDs.removeAll()
                    }
                    .font(.subheadline)
                    Button("清空") { showingClearSetlistConfirmation = true }
                        .font(.subheadline)
                        .foregroundColor(.red)
                }
                if isSelectingSongs {
                    Button(selectedSongIDs.count == currentSongList.count ? "取消全選" : "全選") {
                        toggleSelectAllSongs()
                    }
                    .font(.subheadline)
                }
                Button(isSelectingSongs ? "完成" : "選取") {
                    isReorderingSetlist = false
                    isSelectingSongs.toggle()
                    if !isSelectingSongs {
                        selectedSongIDs.removeAll()
                    }
                }
                .font(.subheadline.weight(.semibold))
            }
            .padding([.horizontal, .top])

            if manager.currentCategory == .all {
                HStack {
                    Menu {
                        Picker("歌曲資料夾", selection: $songFolderFilter) {
                            Text("所有歌曲").tag(SongFolderFilter.all)
                            Text("未分類").tag(SongFolderFilter.unfiled)
                            ForEach(manager.songLibraryStore.folders) { folder in
                                Text(folder.name).tag(SongFolderFilter.folder(folder.id))
                            }
                        }
                    } label: {
                        Label(songFolderFilterTitle, systemImage: "folder")
                    }
                    Spacer()
                    Button("管理資料夾") { showingSongFolders = true }
                        .font(.subheadline)
                }
                .padding(.horizontal)
            }

            if isSelectingSongs {
                HStack(spacing: 10) {
                    Button(role: .destructive) {
                        deleteSelectedSongs()
                    } label: {
                        Label(manager.currentCategory == .all ? "刪除" : "移除", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(selectedSongIDs.isEmpty)

                    if manager.currentCategory == .all {
                        Button {
                            moveSelectedSongs()
                        } label: {
                            Label("加入今日流程", systemImage: "star.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(selectedSongIDs.isEmpty)
                        songFolderMoveMenu(ids: selectedSongIDs)
                            .disabled(selectedSongIDs.isEmpty)
                    }
                }
                .padding(.horizontal)
            }

            List {
                ForEach(currentSongList) { row in
                    let song = row.song
                    let displaySong = song
                    HStack {
                        if isSelectingSongs {
                            Image(systemName: selectedSongIDs.contains(row.id) ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundColor(selectedSongIDs.contains(row.id) ? .blue : .secondary)
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Text(displaySong.title).font(.headline)
                            Text("\(displaySong.segments.count) 個段落").font(.caption).foregroundColor(.gray)
                        }
                        Spacer()
                        if manager.selectedSong?.id == song.id {
                            Image(systemName: "play.circle.fill").foregroundColor(.orange).font(.title3)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if isReorderingSetlist { return }
                        if isSelectingSongs {
                            toggleSongSelection(row.id)
                        } else {
                            manager.selectedSong = displaySong
                        }
                    }
                    .onDrag { NSItemProvider(object: row.sourceSongID.uuidString as NSString) }
                    .contextMenu {
                        Button {
                            onEdit(displaySong, manager.currentCategory == .today, row.sourceSongID)
                        } label: { Label("編輯歌曲", systemImage: "pencil") }
                        if manager.currentCategory == .today {
                            Button(role: .destructive) {
                                manager.removeSetlistEntries(withIDs: [row.id])
                            } label: { Label("從今日流程移除", systemImage: "minus.circle") }
                        } else {
                            Button {
                                manager.addToSetlist(song)
                            } label: {
                                Label("新增至今日流程", systemImage: "star.badge.plus")
                            }
                            songFolderMoveMenu(ids: [row.sourceSongID])
                            Button(role: .destructive) {
                                if let idx = manager.allSongs.firstIndex(where: { $0.id == row.sourceSongID }) {
                                    manager.allSongs.remove(at: idx)
                                }
                            } label: { Label("刪除歌曲", systemImage: "trash") }
                        }
                    }
                }
                .onDelete { offsets in
                    if manager.currentCategory == .today {
                        manager.removeFromSetlist(at: offsets)
                    } else {
                        let ids = Set(offsets.compactMap { currentSongList.indices.contains($0) ? currentSongList[$0].sourceSongID : nil })
                        manager.allSongs.removeAll { ids.contains($0.id) }
                    }
                }
                .onMove { source, destination in
                    if manager.currentCategory == .today {
                        manager.moveSetlistEntries(from: source, to: destination)
                    }
                }
            }
            .listStyle(.plain)
            .environment(\.editMode, .constant(isReorderingSetlist && manager.currentCategory == .today ? .active : .inactive))
        }
        .onChange(of: manager.currentCategory) { _, _ in
            selectedSongIDs.removeAll()
            isSelectingSongs = false
            isReorderingSetlist = false
        }
        .onChange(of: songFolderFilter) { _, _ in
            selectedSongIDs.removeAll()
            isSelectingSongs = false
        }
        .onChange(of: manager.songLibraryStore.folders.map(\.id)) { _, ids in
            if let selectedSongFolderID, !ids.contains(selectedSongFolderID) { songFolderFilter = .all }
        }
        .sheet(isPresented: $showingSongFolders) {
            SongFolderManagerView(store: manager.songLibraryStore)
        }
        .confirmationDialog("清空今日流程？", isPresented: $showingClearSetlistConfirmation, titleVisibility: .visible) {
            Button("清空今日流程", role: .destructive) { manager.clearTodaySetlist() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只會移除流程項目，不會刪除歌曲庫中的歌曲。")
        }
    }

    private var currentSongList: [SongListRowItem] {
        if manager.currentCategory == .all {
            let folders = manager.songLibraryStore.folders
            let songs = manager.allSongs.filter { song in
                switch songFolderFilter {
                case .all: return true
                case .unfiled: return !folders.contains { $0.songIDs.contains(song.id) }
                case .folder(let id): return folders.first(where: { $0.id == id })?.songIDs.contains(song.id) == true
                }
            }
            return songs.map { SongListRowItem(id: $0.id, sourceSongID: $0.id, song: $0) }
        }
        return manager.todaySetlistEntries.map { SongListRowItem(id: $0.id, sourceSongID: $0.sourceSongID, song: $0.song) }
    }

    private var selectedSongFolderID: UUID? {
        if case .folder(let id) = songFolderFilter, manager.currentCategory == .all { return id }
        return nil
    }

    private var songFolderFilterTitle: String {
        switch songFolderFilter {
        case .all: return "所有歌曲"
        case .unfiled: return "未分類"
        case .folder(let id): return manager.songLibraryStore.folders.first(where: { $0.id == id })?.name ?? "所有歌曲"
        }
    }

    private func songFolderMoveMenu(ids: Set<UUID>) -> some View {
        Menu {
            Button("移至未分類") { manager.songLibraryStore.moveSongs(ids, to: nil) }
            ForEach(manager.songLibraryStore.folders) { folder in
                Button(folder.name) { manager.songLibraryStore.moveSongs(ids, to: folder.id) }
            }
        } label: {
            Label("移至資料夾", systemImage: "folder")
        }
    }

    private func toggleSongSelection(_ id: UUID) {
        if selectedSongIDs.contains(id) {
            selectedSongIDs.remove(id)
        } else {
            selectedSongIDs.insert(id)
        }
    }

    private func toggleSelectAllSongs() {
        if selectedSongIDs.count == currentSongList.count {
            selectedSongIDs.removeAll()
        } else {
            selectedSongIDs = Set(currentSongList.map(\.id))
        }
    }

    private func deleteSelectedSongs() {
        guard !selectedSongIDs.isEmpty else { return }
        if manager.currentCategory == .all {
            manager.allSongs.removeAll { selectedSongIDs.contains($0.id) }
            if let selected = manager.selectedSong, selectedSongIDs.contains(selected.id) {
                manager.selectedSong = nil
            }
        } else {
            manager.removeSetlistEntries(withIDs: selectedSongIDs)
        }
        selectedSongIDs.removeAll()
    }

    private func moveSelectedSongs() {
        guard !selectedSongIDs.isEmpty else { return }
        let selectedSongs = manager.allSongs.filter { selectedSongIDs.contains($0.id) }
        selectedSongs.forEach { manager.addToSetlist($0) }
        manager.currentCategory = .today
        selectedSongIDs.removeAll()
        isSelectingSongs = false
    }

}
