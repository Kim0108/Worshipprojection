import SwiftUI
import UIKit
internal import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var manager: LyricManager
    @EnvironmentObject var backgroundManager: BackgroundManager
    var switchMode: ((ProjectionMode) -> Void)? = nil
    
    // 偵測螢幕大小 (iPhone 會是 .compact，iPad 橫向會是 .regular)
    @Environment(\.horizontalSizeClass) var sizeClass
    
    @State private var showingSongEditor = false
    @State private var editingTarget: Song? = nil
    @State private var editingTargetIsSetlist = false
    @State private var editingTargetSourceSongID: UUID?
    @State private var showingExporter = false
    @State private var showingImporter = false
    @State private var showingFileManagement = false
    @State private var exportFormat: ProjectExportFormat = .json
    @State private var exportDocument: WorshipProjectDocument?
    @State private var importErrorMessage: String?
    @State private var songFolderFilter: SongFolderFilter = .all
    @State private var isLayoutEditing = false
    @State private var resizeStartHeight: Double?
    @State private var showingLayoutSettings = false

    @AppStorage("lyricsLivePreviewHeightPad") private var ipadLivePreviewHeight = 320.0
    @AppStorage("lyricsLivePreviewHeightPhone") private var iphoneLivePreviewHeight = 230.0
    @AppStorage("lyricsSegmentColumnCount") private var segmentColumnCount = 3
    @AppStorage("lyricsSegmentCardHeight") private var segmentCardHeight = 80.0
    @AppStorage("lyricsLeftPanelHidden") private var isLeftPanelHidden = false
    
    var body: some View {
        Group {
            // 💡 根據設備自動切換排版
            if sizeClass == .compact {
                iphoneTabView
            } else {
                ipadHStackView
            }
        }
        .sheet(isPresented: Binding(
            get: { showingSongEditor || editingTarget != nil },
            set: {
                if !$0 {
                    showingSongEditor = false
                    editingTarget = nil
                    editingTargetIsSetlist = false
                    editingTargetSourceSongID = nil
                }
            }
        )) {
            SongEditorView(
                manager: manager,
                editingSong: editingTarget,
                editingFromSetlist: editingTargetIsSetlist,
                sourceSongID: editingTargetSourceSongID,
                destinationFolderID: selectedSongFolderID
            )
        }
        .sheet(isPresented: $showingFileManagement) {
            NavigationStack {
                fileManagementArea
                    .navigationTitle("檔案管理")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { showingFileManagement = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showingLayoutSettings) {
            NavigationStack {
                ProjectionLayoutSettingsView(
                    isCompact: sizeClass == .compact,
                    isLayoutEditing: $isLayoutEditing,
                    isLeftPanelHidden: $isLeftPanelHidden,
                    ipadLivePreviewHeight: $ipadLivePreviewHeight,
                    iphoneLivePreviewHeight: $iphoneLivePreviewHeight,
                    segmentColumnCount: $segmentColumnCount,
                    segmentCardHeight: $segmentCardHeight
                )
                    .navigationTitle("版面設定")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { showingLayoutSettings = false }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
        .fileExporter(
            isPresented: $showingExporter,
            document: exportDocument,
            contentType: exportFormat.contentType,
            defaultFilename: exportFormat.defaultFilename
        ) { result in
            if case .failure(let error) = result {
                importErrorMessage = "匯出失敗：\(error.localizedDescription)"
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.worshipProjectPackage, .json, .plainText],
            allowsMultipleSelection: false
        ) { result in
            handleImportResult(result)
        }
        .alert("檔案處理", isPresented: Binding(
            get: { importErrorMessage != nil },
            set: { if !$0 { importErrorMessage = nil } }
        )) {
            Button("知道了", role: .cancel) { importErrorMessage = nil }
        } message: {
            Text(importErrorMessage ?? "")
        }
    }
}

// MARK: - 📱 iPhone 與 iPad 專屬佈局
extension ContentView {
    
// MARK: - 📱 iPhone 專用的底部 TabView 佈局
    private var iphoneTabView: some View {
        TabView {
            // 分頁 1：歌曲清單
            VStack {
                HStack {
                    sidebarIconButton(title: "所有歌曲", icon: "music.note.list", type: .all)
                    sidebarIconButton(title: "今日流程", icon: "star.fill", type: .today)
                    
                    Spacer()

                    Button { showingSongEditor = true } label: {
                        VStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill").font(.title2)
                            Text("新增").font(.caption).bold()
                        }
                        .foregroundColor(.blue)
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 10)
                .background(Color(UIColor.systemGray6))
                
                songListSection
            }
            .tabItem { Label("歌曲", systemImage: "music.note.list") }
            
            // 分頁 2：Live 控制 (預覽 + 歌詞段落)
            VStack(spacing: 0) {
                HStack {
                    Text("Live 控制台")
                        .font(.headline)
                    Spacer()
                    replayBackgroundButton
                    layoutMenu
                    if let switchMode {
                        Button {
                            switchToSlides(using: switchMode)
                        } label: {
                            Label("PPT", systemImage: "rectangle.on.rectangle.angled")
                        }
                        .buttonStyle(.bordered)
                        .contentShape(Rectangle())
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 10)
                .background(Color(UIColor.secondarySystemBackground))
                .zIndex(10)
                livePreviewArea.frame(height: CGFloat(iphoneLivePreviewHeight)).clipped()
                if isLayoutEditing {
                    previewResizeHandle
                } else {
                    Divider()
                }
                lyricSegmentsArea.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(UIColor.secondarySystemBackground))
            .tabItem { Label("歌詞段落", systemImage: "play.tv.fill") }
            
            // 分頁 3：背景素材庫
            backgroundLibraryArea
            .tabItem { Label("背景", systemImage: "photo.fill") }

            fileManagementArea
            .tabItem { Label("檔案", systemImage: "shippingbox.fill") }
        }
    }
    
    // 💻 iPad 專用的橫向佈局 (你原本的設計)
    private var ipadHStackView: some View {
        HStack(spacing: 0) {
            // 左側資源管理區
            if !isLeftPanelHidden {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        // 第一欄
                        VStack(spacing: 18) {
                            sidebarIconButton(title: "所有歌曲", icon: "music.note.list", type: .all)
                            sidebarIconButton(title: "今日流程", icon: "star.fill", type: .today)

                            Spacer()

                            Button {
                                showingFileManagement = true
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: "shippingbox.fill").font(.system(size: 24))
                                    Text("檔案").font(.caption).bold()
                                }
                                .padding(.vertical, 8).padding(.horizontal, 12)
                                .foregroundColor(.teal)
                                .background(Color.teal.opacity(0.1))
                                .cornerRadius(8)
                            }

                            Button {
                                showingSongEditor = true
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: "plus.circle.fill").font(.system(size: 24))
                                    Text("新增歌曲").font(.caption).bold()
                                }
                                .padding(.vertical, 8).padding(.horizontal, 12)
                                .foregroundColor(.blue)
                                .background(Color.blue.opacity(0.1))
                                .cornerRadius(8)
                            }
                        }
                        .frame(width: 90)
                        .padding(.vertical, 30)
                        .background(Color(UIColor.systemGray6))

                        Divider()

                        // 第二欄
                        songListSection.frame(maxWidth: .infinity)
                    }

                    Divider()
                    backgroundLibraryArea.frame(height: 400)
                }
                .frame(width: 450)

                Divider()
            }
            
            // 右側 Live 區
            VStack(spacing: 0) {
                HStack {
                    Text("Live 控制台")
                        .font(.headline)
                        .foregroundColor(.primary)
                    Spacer()
                    replayBackgroundButton
                    layoutMenu
                    if let switchMode {
                        Button {
                            switchToSlides(using: switchMode)
                        } label: {
                            Label("PPT 簡報", systemImage: "rectangle.on.rectangle.angled")
                        }
                        .buttonStyle(.bordered)
                        .contentShape(Rectangle())
                    }
                }
                .padding()
                .background(Color(UIColor.secondarySystemBackground))
                .zIndex(10)
                
                livePreviewArea.frame(height: CGFloat(ipadLivePreviewHeight)).clipped()
                if isLayoutEditing {
                    previewResizeHandle
                } else {
                    Divider()
                }
                lyricSegmentsArea.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(UIColor.secondarySystemBackground))
        }
        .ignoresSafeArea(.all, edges: .bottom)
    }
}

// MARK: - UI 子組件擴充 (功能皆保留你的原版設計)
extension ContentView {
    
    private func sidebarIconButton(title: String, icon: String, type: LyricManager.SidebarCategory) -> some View {
        Button {
            manager.currentCategory = type
        } label: {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.title2)
                Text(title).font(.caption).bold()
            }
            .foregroundColor(manager.currentCategory == type ? .blue : .gray)
            .frame(maxWidth: .infinity)
        }
        .onDrop(of: [.text], isTargeted: nil) { providers in
            providers.first?.loadObject(ofClass: NSString.self) { string, _ in
                if let songID = string as? String {
                    DispatchQueue.main.async {
                        if let song = manager.allSongs.first(where: { $0.id.uuidString == songID }) {
                            manager.addToSetlist(song)
                        }
                    }
                }
            }
            return true
        }
    }
    
    private var songListSection: some View {
        SongLibraryPanel(manager: manager, songFolderFilter: $songFolderFilter) { song, isSetlist, sourceID in
            editingTarget = song
            editingTargetIsSetlist = isSetlist
            editingTargetSourceSongID = sourceID
        }
    }

    private var backgroundLibraryArea: some View {
        BackgroundLibraryPanel(backgroundManager: backgroundManager)
    }

    private var fileManagementArea: some View {
        ProjectFileManagementView(
            manager: manager,
            backgroundManager: backgroundManager,
            exportFormat: $exportFormat,
            onExport: beginProjectExport,
            onImport: beginProjectImport,
            onMessage: { importErrorMessage = $0 }
        )
    }

    private func beginProjectExport() {
        exportDocument = manager.exportPackage(format: exportFormat)
        if showingFileManagement {
            showingFileManagement = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                showingExporter = true
            }
        } else {
            showingExporter = true
        }
    }

    private func beginProjectImport() {
        if showingFileManagement {
            showingFileManagement = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                showingImporter = true
            }
        } else {
            showingImporter = true
        }
    }
    
    private var livePreviewArea: some View {
        VStack {
            ScaledPreviewView(manager: manager, backgroundManager: backgroundManager) // 💡 替換成下方修正後的結構名稱
                .cornerRadius(8)
                .shadow(radius: 3)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.35), lineWidth: 1))
                .padding()
            
            Text("AirPlay 輸出畫面預覽").font(.subheadline.weight(.semibold)).foregroundColor(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.05))
    }

    private var replayBackgroundButton: some View {
        Button {
            backgroundManager.replaySelectedBackground()
        } label: {
            Label("重播背景", systemImage: "arrow.clockwise")
        }
        .buttonStyle(.bordered)
        .disabled(backgroundManager.selectedBackground?.isVideo != true)
    }

    private var layoutMenu: some View {
        Button {
            showingLayoutSettings = true
        } label: {
            Label("版面", systemImage: "slider.horizontal.3")
        }
        .buttonStyle(.bordered)
    }

    private var previewResizeHandle: some View {
        ZStack {
            Divider()
            Capsule()
                .fill(Color.secondary.opacity(0.45))
                .frame(width: 54, height: 5)
        }
        .frame(height: 18)
        .background(Color(UIColor.secondarySystemBackground))
        .contentShape(Rectangle())
        .gesture(
            DragGesture()
                .onChanged { value in
                    let currentHeight = sizeClass == .compact ? iphoneLivePreviewHeight : ipadLivePreviewHeight
                    if resizeStartHeight == nil {
                        resizeStartHeight = currentHeight
                    }
                    let startHeight = resizeStartHeight ?? currentHeight
                    let lowerLimit = sizeClass == .compact ? 160.0 : 240.0
                    let upperLimit = sizeClass == .compact ? 340.0 : 520.0
                    setPreviewHeight(min(max(startHeight + Double(value.translation.height), lowerLimit), upperLimit))
                }
                .onEnded { _ in
                    resizeStartHeight = nil
                }
        )
    }

    private func setPreviewHeight(_ height: Double) {
        if sizeClass == .compact {
            iphoneLivePreviewHeight = height
        } else {
            ipadLivePreviewHeight = height
        }
    }

    private var currentPreviewHeight: Double {
        sizeClass == .compact ? iphoneLivePreviewHeight : ipadLivePreviewHeight
    }

    private var lyricSegmentsArea: some View {
        LyricSegmentsPanel(manager: manager, segmentColumnCount: segmentColumnCount, segmentCardHeight: segmentCardHeight)
    }

    private func handleImportResult(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            let needsStop = url.startAccessingSecurityScopedResource()
            defer {
                if needsStop {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            let data = try Data(contentsOf: url)
            try manager.importProjectData(data, suggestedFilename: url.lastPathComponent)
        } catch {
            importErrorMessage = "匯入失敗：\(error.localizedDescription)"
        }
    }

    private func switchToSlides(using switchMode: (ProjectionMode) -> Void) {
        manager.projectionMode = .slides
        manager.isSlideBlackout = false
        switchMode(.slides)
    }

    private var selectedSongFolderID: UUID? {
        if case .folder(let id) = songFolderFilter, manager.currentCategory == .all { return id }
        return nil
    }

}
