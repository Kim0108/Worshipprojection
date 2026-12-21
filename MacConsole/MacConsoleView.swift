import SwiftUI
import AppKit
internal import UniformTypeIdentifiers

struct MacConsoleView: View {
    @ObservedObject var console: MacConsoleModel
    @State private var section: ConsoleSection = .songs
    @State private var selectedSongID: UUID?
    @State private var selectedSetlistEntryID: UUID?
    @State private var songFolderID: UUID?
    @State private var search = ""
    @State private var sidebarVisible = true
    @State private var sidebarOverlay = false
    @State private var isNarrow = false
    @State private var managingSlides = false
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
        case songs = "歌曲", setlist = "流程", backgrounds = "背景", slides = "投影片"
        var id: Self { self }
        var icon: String {
            switch self {
            case .songs: "music.note.list"
            case .setlist: "star.fill"
            case .backgrounds: "photo.on.rectangle"
            case .slides: "rectangle.on.rectangle"
            }
        }
        var title: String {
            switch self {
            case .songs: "歌曲庫"
            case .setlist: "今日流程"
            case .backgrounds: "背景素材"
            case .slides: "投影片庫"
            }
        }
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
        GeometryReader { geometry in
            let narrow = geometry.size.width < 1000
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    if !narrow && sidebarVisible {
                        sidebar
                            .frame(width: 300)
                        Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1)
                    }
                    liveWorkspace
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if narrow && sidebarOverlay {
                    Color.black.opacity(0.22)
                        .ignoresSafeArea()
                        .onTapGesture { sidebarOverlay = false }
                    sidebar
                        .frame(width: min(320, geometry.size.width * 0.8))
                        .background(.regularMaterial)
                        .shadow(color: .black.opacity(0.2), radius: 18, x: 5)
                        .transition(.move(edge: .leading))
                }
            }
            .onAppear { isNarrow = narrow }
            .onChange(of: narrow) { _, value in
                isNarrow = value
                sidebarOverlay = false
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        if isNarrow { sidebarOverlay.toggle() } else { sidebarVisible.toggle() }
                    }
                } label: {
                    Label("資源側欄", systemImage: "sidebar.left")
                }
                .help("顯示或隱藏資源側欄")
            }
            ToolbarItem(placement: .principal) {
                Picker("投影模式", selection: $console.mode) {
                    Label("歌詞", systemImage: "music.mic").tag(ProjectionMode.lyricsWithBackground)
                    Label("簡報", systemImage: "rectangle.on.rectangle").tag(ProjectionMode.slides)
                }
                .pickerStyle(.segmented)
                .frame(width: 190)
                .onChange(of: console.mode) { _, mode in
                    if mode == .slides { section = .slides }
                    else if section == .slides { section = .songs }
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                WebTeleprompterButton(console: console, web: console.web)
                Menu {
                    ForEach(console.screens, id: \.self) { screen in
                        Button {
                            console.screenID = MacConsoleModel.id(for: screen)
                            if console.projectionOpen { console.openProjection() }
                        } label: {
                            if console.screenID == MacConsoleModel.id(for: screen) {
                                Label(screen.localizedName, systemImage: "checkmark")
                            } else {
                                Text(screen.localizedName)
                            }
                        }
                    }
                } label: {
                    Label("選擇顯示器", systemImage: "display.2")
                }
                Menu {
                    Button("匯入專案") { startImport(.project) }
                    Menu("匯出專案") {
                        ForEach(ProjectExportFormat.allCases) { format in
                            Button(format.title) { exportFormat = format; exporting = true }
                        }
                    }
                } label: {
                    Label("更多功能", systemImage: "ellipsis.circle")
                }
            }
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
            do {
                let urls = try result.get()
                switch importing {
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
            Button("取消", role: .cancel) { newFolderName = "" }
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

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                ForEach(ConsoleSection.allCases) { item in
                    Button {
                        section = item
                        search = ""
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: item.icon).font(.system(size: 17, weight: .semibold))
                            Text(item.rawValue).font(.caption.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .foregroundStyle(section == item ? Color.accentColor : Color.secondary)
                        .background(section == item ? Color.accentColor.opacity(0.13) : .clear,
                                    in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            Divider()
            HStack {
                Text(section.title).font(.title3.weight(.bold))
                Spacer()
                sidebarActions
                if isNarrow {
                    Button { sidebarOverlay = false } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            if section == .songs || section == .setlist {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜尋\(section.title)", text: $search)
                        .textFieldStyle(.plain)
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                    }
                }
                .padding(9)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                .padding(.horizontal, 16)
                .padding(.top, 10)
            }
            switch section {
            case .songs: songList
            case .setlist: setlistList
            case .backgrounds: backgroundList
            case .slides: slideList
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: section) { _, value in
            if value == .songs { selectedSetlistEntryID = nil }
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    @ViewBuilder private var sidebarActions: some View {
        switch section {
        case .songs:
            Menu {
                Button("新增歌曲") { editing = Song(title: "", rawText: "") }
                Button("新增資料夾") { createFolder(.songs) }
            } label: { Image(systemName: "plus") }
            .help("新增歌曲或資料夾")
        case .setlist:
            Button("清空") { confirmingClear = true }.disabled(console.setlist.entries.isEmpty)
        case .backgrounds:
            Menu {
                Button("匯入圖片或影片") { startImport(.background) }
                Button("新增資料夾") { createFolder(.backgrounds) }
            } label: { Image(systemName: "plus") }
        case .slides:
            Menu {
                Button("匯入圖片或 PDF") { startImport(.slides) }
                Button("新增簡報") { createFolder(.slides) }
            } label: { Image(systemName: "plus") }
        }
    }

    private var songList: some View {
        VStack(spacing: 0) {
            Picker("資料夾", selection: $songFolderID) {
                Text("全部歌曲").tag(nil as UUID?)
                ForEach(console.songs.folders) { Text($0.name).tag(Optional($0.id)) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            let songs = console.songs.songs.filter { song in
                let inFolder = songFolderID == nil || console.songs.folders.first(where: { $0.id == songFolderID })?.songIDs.contains(song.id) == true
                return inFolder && matches(song.title)
            }
            List(songs, selection: $selectedSongID) { song in
                Label(song.title, systemImage: "music.note")
                    .tag(song.id)
                    .contextMenu {
                        Button("編輯") { editing = song }
                        Button("加入今日流程") { console.setlist.append(song) }
                        Menu("移至資料夾") {
                            Button("未分類") { console.songs.moveSongs([song.id], to: nil) }
                            ForEach(console.songs.folders) { folder in
                                Button(folder.name) { console.songs.moveSongs([song.id], to: folder.id) }
                            }
                        }
                        Button("刪除", role: .destructive) { requestRemoval(.song(song.id)) }
                    }
            }
            .listStyle(.sidebar)
        }
        .onChange(of: selectedSongID) { _, _ in
            if section == .songs {
                selectedSetlistEntryID = nil
                if isNarrow { sidebarOverlay = false }
            }
        }
    }

    private var setlistList: some View {
        List(selection: $selectedSetlistEntryID) {
            ForEach(console.setlist.entries.filter { matches($0.song.title) }) { entry in
                Label(entry.song.title, systemImage: "star")
                    .tag(entry.id)
                    .contextMenu {
                        Button("編輯") { editing = entry.song }
                        Button("移出流程", role: .destructive) { console.setlist.remove(withIDs: [entry.id]) }
                    }
            }
            .onMove { source, destination in
                if search.isEmpty { console.setlist.move(from: source, to: destination) }
            }
        }
        .listStyle(.sidebar)
        .onChange(of: selectedSetlistEntryID) { _, id in
            if let entry = console.setlist.entries.first(where: { $0.id == id }) {
                selectedSongID = entry.sourceSongID
                if isNarrow { sidebarOverlay = false }
            }
        }
    }

    private var backgroundList: some View {
        VStack(spacing: 8) {
            Picker("資料夾", selection: $console.backgroundFolderID) {
                Text("選擇資料夾").tag(nil as UUID?)
                ForEach(console.backgrounds) { Text($0.name).tag(Optional($0.id)) }
            }
            .padding(.horizontal, 16)
            Button("純黑背景") { console.selectedBackground = nil }
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(console.backgrounds.first(where: { $0.id == console.backgroundFolderID })?.backgrounds ?? []) { item in
                        Button {
                            console.selectedBackground = item
                            console.mode = .lyricsWithBackground
                            console.blackout = false
                            if isNarrow { sidebarOverlay = false }
                        } label: {
                            HStack {
                                MediaThumbnail(url: item.fileURL, video: item.isVideo)
                                Text(item.displayName).lineLimit(2)
                                Spacer(minLength: 0)
                                if console.selectedBackground?.id == item.id {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.orange)
                                }
                            }
                            .padding(8)
                            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if let folder = console.backgroundFolderID {
                                Button("刪除", role: .destructive) { requestRemoval(.background(folder, item.id)) }
                            }
                        }
                    }
                }.padding(12)
            }
        }
        .padding(.top, 10)
    }

    private var slideList: some View {
        VStack(spacing: 8) {
            Picker("簡報", selection: $console.slideFolderID) {
                Text("選擇簡報").tag(nil as UUID?)
                ForEach(console.slides) { Text($0.name).tag(Optional($0.id)) }
            }
            .padding(.horizontal, 16)
            .onChange(of: console.slideFolderID) { _, _ in console.slideIndex = 0 }
            Toggle("管理投影片", isOn: $managingSlides)
                .toggleStyle(.checkbox)
                .padding(.horizontal, 16)
            if managingSlides {
                List {
                    ForEach(Array(console.activeSlides.enumerated()), id: \.element.id) { index, slide in
                        Button {
                            console.selectSlide(index)
                            if isNarrow { sidebarOverlay = false }
                        } label: {
                            HStack {
                                MediaThumbnail(url: slide.fileURL, video: false)
                                VStack(alignment: .leading) {
                                    Text("第 \(index + 1) 張").font(.caption).foregroundStyle(.secondary)
                                    Text(slide.displayName).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                if console.mode == .slides && console.slideIndex == index && !console.blackout {
                                    Image(systemName: "dot.radiowaves.left.and.right").foregroundStyle(.orange)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("刪除", role: .destructive) { requestRemoval(.slide(slide.id)) }
                        }
                    }
                    .onMove { console.moveSlides(from: $0, to: $1) }
                }
                .listStyle(.sidebar)
            } else {
                Text("\(console.activeSlides.count) 張投影片")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
        .padding(.top, 10)
    }

    private var liveWorkspace: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Live 控制台", systemImage: "play.tv.fill")
                            .font(.title2.weight(.bold))
                        Spacer()
                        statusBadge
                    }
                    MacProjectionView(console: console, display: .preview)
                        .aspectRatio(16/9, contentMode: .fit)
                        .frame(maxWidth: 680, maxHeight: min(geometry.size.height * 0.43, 350))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.primary.opacity(0.12), lineWidth: 1))
                        .shadow(color: .black.opacity(0.14), radius: 12, y: 5)
                        .frame(maxWidth: .infinity)
                    HStack(spacing: 10) {
                        Button { console.toggleBlackout() } label: {
                            Label(console.blackout ? "恢復畫面" : "黑畫面", systemImage: console.blackout ? "eye" : "eye.slash")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(console.blackout ? .green : .black)
                        .controlSize(.large)
                        if console.mode == .slides {
                            Button { console.step(-1) } label: { Label("上一張", systemImage: "chevron.left") }
                                .disabled(console.slideIndex <= 0 || console.activeSlides.isEmpty)
                            Button { console.step(1) } label: { Label("下一張", systemImage: "chevron.right") }
                                .disabled(console.slideIndex >= console.activeSlides.count - 1)
                            Text("\(console.activeSlides.isEmpty ? 0 : console.slideIndex + 1) / \(console.activeSlides.count)")
                                .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        } else if console.selectedBackground?.isVideo == true {
                            Button { console.playback.restart(console.selectedBackground!) } label: {
                                Label("重播背景", systemImage: "arrow.clockwise")
                            }
                        }
                        Spacer()
                        Button {
                            if console.projectionOpen { console.output.close() } else { console.openProjection() }
                        } label: {
                            Label(console.projectionOpen ? "停止投影" : "開始投影",
                                  systemImage: console.projectionOpen ? "stop.rectangle" : "play.rectangle")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 14)
                Divider()
                if console.mode == .lyricsWithBackground {
                    lyricControls
                } else {
                    slideControls
                }
            }
        }
    }

    private var statusBadge: some View {
        HStack(spacing: 6) {
            Circle().fill(console.blackout ? Color.red : console.projectionOpen ? Color.green : Color.secondary)
                .frame(width: 8, height: 8)
            Text(console.blackout ? "黑畫面" : console.projectionOpen ? "投影中" : "僅預覽")
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.primary.opacity(0.06), in: Capsule())
    }

    private var lyricControls: some View {
        let song = console.setlist.entries.first(where: { $0.id == selectedSetlistEntryID })?.song
            ?? console.songs.song(withID: selectedSongID ?? UUID())
            ?? console.setlist.entries.first(where: { $0.sourceSongID == selectedSongID })?.song
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(song?.title ?? "歌詞段落").font(.headline)
                if let song {
                    Menu {
                        Button("編輯歌曲") { editing = song }
                        Button("加入今日流程") { console.setlist.append(song) }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .help("歌曲操作")
                }
                Spacer()
                Button("清空文字") { console.clearLyrics() }
                    .disabled(console.liveText.isEmpty)
            }
            if let song {
                GeometryReader { geometry in
                    let count = max(1, min(4, Int(geometry.size.width / 180)))
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: count), spacing: 10) {
                            ForEach(song.segments) { segment in
                                let active = !console.blackout && console.liveSongID == song.id && console.liveSegmentID == segment.id
                                Button {
                                    console.take(segment, from: song)
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack {
                                            Text(segment.label).font(.headline)
                                            Spacer(minLength: 0)
                                            if active { Image(systemName: "dot.radiowaves.left.and.right") }
                                        }
                                        Text(segment.content).font(.caption).lineLimit(2)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
                                    .padding(12)
                                    .foregroundStyle(active ? Color.white : Color.accentColor)
                                    .background(active ? Color.orange : Color.accentColor.opacity(0.11),
                                                in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12)
                                        .stroke(active ? Color.orange : Color.accentColor.opacity(0.22), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                .accessibilityValue(active ? "投放中" : "")
                            }
                        }
                    }
                }
            } else {
                emptyState("選取歌曲以顯示段落", icon: "music.note.list")
            }
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var slideControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("投影片").font(.headline)
            if console.activeSlides.isEmpty {
                emptyState("從投影片庫匯入圖片或 PDF", icon: "rectangle.on.rectangle")
            } else {
                GeometryReader { geometry in
                    let count = max(1, min(4, Int(geometry.size.width / 150)))
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: count), spacing: 10) {
                            ForEach(Array(console.activeSlides.enumerated()), id: \.element.id) { index, slide in
                                Button { console.selectSlide(index) } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        MediaThumbnail(url: slide.fileURL, video: false, large: true)
                                        Text("第 \(index + 1) 張").font(.caption.weight(.semibold))
                                    }
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(console.slideIndex == index ? Color.orange.opacity(0.18) : Color.primary.opacity(0.05),
                                                in: RoundedRectangle(cornerRadius: 12))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func emptyState(_ title: String, icon: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 28))
            Text(title).font(.callout)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func matches(_ title: String) -> Bool {
        search.isEmpty || title.localizedCaseInsensitiveContains(search)
    }

    private func requestRemoval(_ value: Removal) {
        removal = value
        showingRemoval = true
    }

    private func createFolder(_ kind: ConsoleSection) {
        folderKind = kind
        sidebarOverlay = false
        creatingFolder = true
    }

    private func startImport(_ kind: ImportKind) {
        importing = kind
        sidebarOverlay = false
        showingImporter = true
    }
}

private struct WebTeleprompterButton: View {
    let console: MacConsoleModel
    @ObservedObject var web: WebTeleprompterServer
    @State private var showingPanel = false
    @State private var copied = false

    var body: some View {
        Button {
            copied = false
            showingPanel.toggle()
        } label: {
            Label("Web 提詞", systemImage: web.isRunning ? "network" : "network")
        }
        .help("開啟 Web 提詞機")
        .popover(isPresented: $showingPanel, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Web 提詞機").font(.headline)
                if web.isRunning {
                    if let url = web.urlString {
                        Text(url)
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                        Button {
                            let pasteboard = NSPasteboard.general
                            pasteboard.clearContents()
                            copied = pasteboard.setString(url, forType: .string)
                        } label: {
                            Label(copied ? "已複製網址" : "複製網址", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                    } else {
                        Text(web.statusMessage).foregroundStyle(.secondary)
                    }
                    Button("停止 Web 提詞機") {
                        console.toggleWeb()
                        copied = false
                    }
                } else {
                    Text("啟動後，同一區域網路的裝置可用瀏覽器觀看目前歌詞。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    if web.statusMessage.hasPrefix("啟動失敗") {
                        Text(web.statusMessage).font(.caption).foregroundStyle(.red)
                    }
                    Button("啟動 Web 提詞機") { console.toggleWeb() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(16)
            .frame(width: 300, alignment: .leading)
        }
        .onChange(of: web.urlString) { _, _ in copied = false }
    }
}

private struct MediaThumbnail: View {
    let url: URL
    let video: Bool
    var large = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.12)
            if !video, let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "film").foregroundStyle(.secondary)
            }
        }
        .frame(width: large ? nil : 58, height: large ? 72 : 36)
        .frame(maxWidth: large ? .infinity : nil)
        .clipShape(RoundedRectangle(cornerRadius: 6))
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
