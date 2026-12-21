import SwiftUI
import AppKit
internal import UniformTypeIdentifiers

struct MacConsoleView: View {
    @ObservedObject var console: MacConsoleModel
    @State private var section: ConsoleSection = .songs
    @State private var selectedSongID: UUID?
    @State private var songFolderID: UUID?
    @State private var editing: Song?
    @State private var importing: ImportKind = .project
    @State private var showingImporter = false
    @State private var exporting = false
    @State private var exportFormat: ProjectExportFormat = .json
    @State private var confirmingClear = false
    @State private var newFolderName = ""
    @State private var creatingFolder = false
    @State private var folderKind: ConsoleSection = .slides
    @State private var removal: Removal?
    @State private var showingRemoval = false

    private enum Removal {
        case song(UUID), background(UUID, UUID), slide(UUID)
    }

    private enum ConsoleSection: String, CaseIterable, Identifiable {
        case songs = "歌曲庫", setlist = "今日流程", backgrounds = "背景", slides = "投影片"
        var id: Self { self }
    }

    private enum ImportKind {
        case project, background, slides
        var types: [UTType] {
            switch self {
            case .project: [.json, .plainText, .worshipProjectPackage]
            case .background: [.image, .movie]
            case .slides: [.image, .pdf]
            }
        }
    }

    var body: some View {
        HSplitView {
            library
                .frame(minWidth: 250, idealWidth: 320, maxWidth: 420)
            workspace
                .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
        }
        .sheet(item: $editing) { song in
            MacSongEditor(song: song) { updated in
                if console.songs.song(withID: updated.id) == nil {
                    if !console.setlist.entries.contains(where: { $0.sourceSongID == updated.id }) {
                        console.songs.songs.append(updated)
                    }
                } else {
                    console.songs.updateExisting(updated, sourceID: updated.id)
                }
                selectedSongID = updated.id
                console.setlist.updateSnapshots(sourceSongID: updated.id, with: updated)
            }
        }
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: importing.types, allowsMultipleSelection: true) { result in
            let kind = importing
            do {
                let urls = try result.get()
                switch kind {
                case .project:
                    for url in urls { try console.importProject(url) }
                case .background: console.importMedia(urls, asSlides: false)
                case .slides: console.importMedia(urls, asSlides: true)
                }
            } catch { console.errorMessage = error.localizedDescription }
        }
        .fileExporter(isPresented: $exporting, document: console.exportProject(exportFormat),
                      contentType: exportFormat.contentType, defaultFilename: exportFormat.defaultFilename) { result in
            if case .failure(let error) = result { console.errorMessage = error.localizedDescription }
        }
        .alert("清空今日流程？", isPresented: $confirmingClear) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { console.setlist.clear() }
        }
        .confirmationDialog("確定刪除？媒體檔案刪除後無法復原。", isPresented: $showingRemoval) {
            Button("刪除", role: .destructive) {
                if let removal {
                    switch removal {
                    case .song(let id): console.songs.songs.removeAll { $0.id == id }
                    case .background(let folder, let id): console.removeBackground(id, from: folder)
                    case .slide(let id): console.removeSlide(id)
                    }
                }
                removal = nil
            }
            Button("取消", role: .cancel) { removal = nil }
        }
        .alert("新增資料夾", isPresented: $creatingFolder) {
            TextField("名稱", text: $newFolderName)
            Button("取消", role: .cancel) {}
            Button("新增") {
                switch folderKind {
                case .slides: console.createSlideFolder(newFolderName)
                case .backgrounds: console.createBackgroundFolder(newFolderName)
                case .songs: console.songs.createFolder(named: newFolderName)
                case .setlist: break
                }
                newFolderName = ""
            }
        }
        .alert("操作提示", isPresented: Binding(
            get: { console.errorMessage != nil },
            set: { if !$0 { console.errorMessage = nil } }
        )) {
            Button("確定") { console.errorMessage = nil }
        } message: { Text(console.errorMessage ?? "") }
    }

    private func requestRemoval(_ value: Removal) {
        removal = value
        showingRemoval = true
    }

    private func startImport(_ kind: ImportKind) {
        importing = kind
        showingImporter = true
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("資料庫", selection: $section) {
                ForEach(ConsoleSection.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.menu)
            switch section {
            case .songs: songList
            case .setlist: setlistList
            case .backgrounds: backgroundList
            case .slides: slideList
            }
            Spacer(minLength: 0)
            Divider()
            HStack {
                Button("匯入專案") { startImport(.project) }
                Menu("匯出") {
                    ForEach(ProjectExportFormat.allCases) { format in
                        Button(format.title) { exportFormat = format; exporting = true }
                    }
                }
            }
            Button(console.liveOutput.multipeerManager.isActive ? "停止提詞同步" : "啟動提詞同步") { console.toggleSync() }
            Text("已連線 \(console.liveOutput.multipeerManager.connectedPeers.count) 台")
                .font(.caption).foregroundStyle(.secondary)
            Button(console.web.isRunning ? "停止 Web 提詞機" : "啟動 Web 提詞機") { console.toggleWeb() }
            if let url = console.web.urlString { Text(url).textSelection(.enabled).font(.caption) }
            Text(console.web.statusMessage).font(.caption).foregroundStyle(.secondary)
        }
        .padding()
    }

    private var songList: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("歌曲庫").font(.headline)
                Spacer()
                Menu("新增") {
                    Button("歌曲") { editing = Song(title: "", rawText: "") }
                    Button("歌曲資料夾") { folderKind = .songs; creatingFolder = true }
                }
            }
            Picker("歌曲資料夾", selection: $songFolderID) {
                Text("全部歌曲").tag(nil as UUID?)
                ForEach(console.songs.folders) { Text($0.name).tag(Optional($0.id)) }
            }
            let visibleSongs = console.songs.songs.filter { song in
                guard let songFolderID else { return true }
                return console.songs.folders.first(where: { $0.id == songFolderID })?.songIDs.contains(song.id) == true
            }
            List(visibleSongs, selection: $selectedSongID) { song in
                Text(song.title).tag(song.id)
                    .contextMenu {
                        Button("編輯") { editing = song }
                        Button("加入今日流程") { console.setlist.append(song) }
                        Menu("移至資料夾") {
                            Button("未分類") { console.songs.moveSongs([song.id], to: nil) }
                            ForEach(console.songs.folders) { folder in
                                Button(folder.name) { console.songs.moveSongs([song.id], to: folder.id) }
                            }
                        }
                        Button("刪除歌曲", role: .destructive) { requestRemoval(.song(song.id)) }
                    }
            }
            if let song = console.songs.song(withID: selectedSongID ?? UUID()) {
                HStack {
                    Button("編輯") { editing = song }
                    Button("加入流程") { console.setlist.append(song) }
                }
            }
        }
    }

    private var setlistList: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("今日流程").font(.headline)
                Spacer()
                Button("清空") { confirmingClear = true }
            }
            List {
                ForEach(console.setlist.entries) { entry in
                    Button(entry.song.title) { selectedSongID = entry.sourceSongID }
                }
                .onMove { console.setlist.move(from: $0, to: $1) }
                .onDelete { console.setlist.remove(at: $0) }
            }
            if let entry = console.setlist.entries.first(where: { $0.sourceSongID == selectedSongID }) {
                Button("編輯流程歌曲") { editing = entry.song }
            }
            Text("拖曳調整順序，或使用刪除操作。").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var backgroundList: some View {
        VStack(alignment: .leading) {
            HStack {
                Button("匯入圖片或影片") { startImport(.background) }
                Button("新增資料夾") { folderKind = .backgrounds; creatingFolder = true }
            }
            Picker("背景資料夾", selection: $console.backgroundFolderID) {
                Text("選擇資料夾").tag(nil as UUID?)
                ForEach(console.backgrounds) { Text($0.name).tag(Optional($0.id)) }
            }
            Button("純黑背景") { console.selectedBackground = nil }
            List {
                ForEach(console.backgrounds.filter { $0.id == console.backgroundFolderID }) { folder in
                    Section(folder.name) {
                        ForEach(folder.backgrounds) { item in
                            Button(item.displayName) {
                                console.selectedBackground = item
                                console.mode = .lyricsWithBackground
                                console.blackout = false
                            }
                            .foregroundStyle(console.selectedBackground?.id == item.id ? Color.accentColor : .primary)
                            .contextMenu {
                                Button("刪除背景", role: .destructive) { requestRemoval(.background(folder.id, item.id)) }
                            }
                        }
                    }
                }
            }
        }
    }

    private var slideList: some View {
        VStack(alignment: .leading) {
            Picker("簡報", selection: $console.slideFolderID) {
                Text("選擇簡報").tag(nil as UUID?)
                ForEach(console.slides) { Text($0.name).tag(Optional($0.id)) }
            }
            .onChange(of: console.slideFolderID) { _, _ in console.slideIndex = 0 }
            HStack {
                Button("新增簡報") { folderKind = .slides; creatingFolder = true }
                Button("匯入圖片／PDF") { startImport(.slides) }
            }
            List {
                ForEach(Array(console.activeSlides.enumerated()), id: \.element.id) { index, slide in
                    Button("\(index + 1). \(slide.displayName)") { console.selectSlide(index) }
                        .foregroundStyle(console.mode == .slides && console.slideIndex == index ? Color.accentColor : .primary)
                        .contextMenu {
                            Button("刪除投影片", role: .destructive) { requestRemoval(.slide(slide.id)) }
                        }
                }
                .onMove { console.moveSlides(from: $0, to: $1) }
            }
        }
    }

    private var workspace: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("投影預覽").font(.title2.bold())
                    Spacer()
                    Picker("模式", selection: $console.mode) {
                        ForEach(ProjectionMode.allCases) { Text($0.title).tag($0) }
                    }.frame(maxWidth: 230)
                    .onChange(of: console.mode) { _, _ in console.publish() }
                }
                MacProjectionView(console: console, display: .preview)
                    .aspectRatio(16/9, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                HStack {
                    Button("黑畫面") { console.toggleBlackout() }
                    if console.mode == .slides {
                        Button("上一張") { console.step(-1) }
                        Button("下一張") { console.step(1) }
                    }
                    Spacer()
                    Text(console.blackout ? "黑畫面" : "投影內容").foregroundStyle(.secondary)
                }
                Divider()
                if console.mode == .lyricsWithBackground {
                    lyricControls
                } else {
                    Text("從投影片清單選擇頁面。方向鍵可切換投影片。")
                        .foregroundStyle(.secondary)
                }
                Divider()
                HStack {
                    Picker("投影顯示器", selection: $console.screenID) {
                        Text("選擇顯示器").tag(nil as NSNumber?)
                        ForEach(console.screens, id: \.self) { screen in
                            Text(screen.localizedName).tag(Optional(MacConsoleModel.id(for: screen)))
                        }
                    }
                    .onChange(of: console.screenID) { _, _ in
                        if console.projectionOpen { console.openProjection() }
                    }
                    Button(console.projectionOpen ? "停止投影" : "開始投影") {
                        if console.projectionOpen { console.output.close() } else { console.openProjection() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(24)
        }
    }

    private var lyricControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("歌詞段落").font(.headline)
            let song = console.songs.song(withID: selectedSongID ?? UUID())
                ?? console.setlist.entries.first(where: { $0.sourceSongID == selectedSongID })?.song
            if let song {
                Text(song.title).foregroundStyle(.secondary)
                ForEach(song.segments) { segment in
                    Button {
                        console.take(segment, from: song)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(segment.label).font(.headline)
                            Text(segment.content).lineLimit(3).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                }
            } else {
                Text("請從歌曲庫或今日流程選擇歌曲。").foregroundStyle(.secondary)
            }
        }
    }
}

private struct MacSongEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var song: Song
    var onSave: (Song) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("編輯歌曲").font(.title2.bold())
            TextField("歌曲名稱", text: $song.title)
            Text("歌詞（以 [主歌]、[副歌] 標記段落）").font(.caption)
            TextEditor(text: $song.rawText).frame(minHeight: 220)
                .border(Color.secondary.opacity(0.3))
            HStack {
                Text("字體大小")
                Slider(value: $song.style.fontSize, in: 20...180)
                Text("\(Int(song.style.fontSize))")
            }
            HStack {
                Text("行距")
                Slider(value: $song.style.lineSpacing, in: 0...80)
                Text("\(Int(song.style.lineSpacing))")
            }
            HStack {
                Text("垂直位置")
                Slider(value: $song.style.verticalPosition, in: 0.1...0.9)
            }
            HStack {
                Text("左右留白")
                Slider(value: $song.style.horizontalPaddingRatio, in: 0...0.3)
            }
            HStack {
                Text("淡入淡出時間")
                Slider(value: $song.style.transitionDuration, in: 0...2)
                Text(String(format: "%.2f", song.style.transitionDuration))
            }
            ColorPicker("文字顏色", selection: Binding(
                get: { song.style.textColor.asColor },
                set: { color in
                    if let rgb = NSColor(color).usingColorSpace(.deviceRGB) {
                        song.style.textColor = ColorData(r: Double(rgb.redComponent), g: Double(rgb.greenComponent), b: Double(rgb.blueComponent))
                    }
                }
            ), supportsOpacity: false)
            Picker("對齊", selection: $song.style.horizontalAlignment) {
                ForEach(TextHorizontalAlignment.allCases) { Text($0.title).tag($0) }
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("儲存") {
                    song.parseSegments()
                    onSave(song)
                    dismiss()
                }
                .disabled(song.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}
