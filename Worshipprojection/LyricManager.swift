import SwiftUI
import UIKit
internal import Combine
import PhotosUI
internal import UniformTypeIdentifiers

class LyricManager: ObservableObject {
    @Published var appRole: AppRole?

    let songLibraryStore = SongLibraryStore()
    let setlistStore = SetlistStore()
    let backgroundLibraryStore = BackgroundLibraryStore()
    let slideLibraryStore = SlideLibraryStore()
    let projectionStateStore = ProjectionStateStore()
    let liveOutputService = LiveOutputService()
    let backgroundPlaybackCoordinator = BackgroundPlaybackCoordinator()
    let backgroundTransitionStore = BackgroundTransitionStore()
    let resourceMonitor = DeviceResourceMonitor()
    private lazy var projectPackageService = ProjectPackageService(songStore: songLibraryStore, setlistStore: setlistStore)
    var projectionMode: ProjectionMode {
        get { projectionStateStore.projectionMode }
        set { projectionStateStore.projectionMode = newValue }
    }
    var isSlideBlackout: Bool {
        get { projectionStateStore.isSlideBlackout }
        set { projectionStateStore.isSlideBlackout = newValue }
    }
    var activeStyle: TextSettings {
        get { projectionStateStore.activeStyle }
        set { projectionStateStore.activeStyle = newValue }
    }
    var activeLyricContent: String {
        get { projectionStateStore.activeLyricContent }
        set { projectionStateStore.activeLyricContent = newValue }
    }
    var selectedBackground: BackgroundItem? {
        get { projectionStateStore.selectedBackground }
        set { projectionStateStore.selectedBackground = newValue }
    }
    var previousBackground: BackgroundItem? {
        get { projectionStateStore.previousBackground }
        set { projectionStateStore.previousBackground = newValue }
    }
    var multipeerManager: MultipeerManager { liveOutputService.multipeerManager }
    var webServer: WebTeleprompterServer { liveOutputService.webServer }
    var allSongs: [Song] {
        get { songLibraryStore.songs }
        set { songLibraryStore.songs = newValue }
    }
    var todaySetlistEntries: [SetlistEntry] {
        get { setlistStore.entries }
        set { setlistStore.entries = newValue }
    }
    var backgroundFolders: [BackgroundFolder] {
        get { backgroundLibraryStore.folders }
        set { backgroundLibraryStore.folders = newValue }
    }
    var activeBackgroundFolderID: UUID? {
        get { backgroundLibraryStore.activeFolderID }
        set { backgroundLibraryStore.activeFolderID = newValue }
    }
    var slideFolders: [SlideFolder] {
        get { slideLibraryStore.folders }
        set { slideLibraryStore.folders = newValue }
    }
    var activeSlideIndex: Int {
        get { slideLibraryStore.activeIndex }
        set { slideLibraryStore.activeIndex = newValue }
    }
    var activeSlideFolderID: UUID? {
        get { slideLibraryStore.activeFolderID }
        set { slideLibraryStore.activeFolderID = newValue }
    }
    
// 💡 新增：儲存與內存的顯示字串
    var storageUsageString: String { resourceMonitor.storageUsageString }
    var memoryUsageString: String { resourceMonitor.memoryUsageString }
    
    // --- 1. 資料庫：歌詞與背景 ---
    // ⭐️ 新增：今日流程與分類狀態
    
    enum SidebarCategory { case all, today }
    @Published var currentCategory: SidebarCategory = .today
    @Published var selectedSong: Song? // 單純紀錄選中的歌供 UI 預備，不觸發 Live 畫面
    
    
// 💡 在變數宣告區，加上這行（用來儲存訂閱狀態）
    private var cancellables = Set<AnyCancellable>()

    init() {
        updateStorageUsage() // 💡 啟動時先算一次容量
        resourceMonitor.startMonitoring()
        clearTempDirectory()
        // 在 LyricManager 的 init() 裡面：
        projectionStateStore.onStateChanged = { [weak self] state in
            self?.liveOutputService.publish(state)
        }
        projectionStateStore.onBackgroundChanged = { [weak self] oldItem, newItem in
            self?.backgroundTransitionStore.transition(from: oldItem, to: newItem)
        }
        liveOutputService.onReceivedState = { [weak self] state in
            self?.projectionStateStore.applyRemote(state)
        }
        liveOutputService.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.objectWillChange.send() } }
            .store(in: &cancellables)
        projectionStateStore.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.objectWillChange.send() } }
            .store(in: &cancellables)

        songLibraryStore.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.objectWillChange.send() }
            }
            .store(in: &cancellables)

        setlistStore.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.objectWillChange.send() }
            }
            .store(in: &cancellables)

        backgroundLibraryStore.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.objectWillChange.send() }
            }
            .store(in: &cancellables)

        slideLibraryStore.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.objectWillChange.send() }
            }
            .store(in: &cancellables)

        resourceMonitor.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.objectWillChange.send() } }
            .store(in: &cancellables)
    }

    func setRole(_ role: AppRole) { appRole = role; liveOutputService.setRole(role) }

    func leaveCurrentRole() {
        appRole = nil
        liveOutputService.leaveRole()
    }

    func setBroadcasting(_ enabled: Bool) { liveOutputService.setBroadcasting(enabled) }
// MARK: - 🗑️ 修正版：實體物理刪除背景
    // 💡 同時刪除硬碟實體檔案、清空記憶體播放器、並從對應的資料夾陣列中移除
    // MARK: - 📊 效能與內存監測工具
    
    /// 核心功能：計算沙盒 Documents 資料夾的總大小
    func updateStorageUsage() { resourceMonitor.updateStorageUsage() }
    func updateMemoryUsage() { resourceMonitor.updateMemoryUsage() }
    func addToSetlist(_ song: Song) {
        todaySetlistEntries.append(SetlistEntry(song: canonicalSong(for: song)))
    }
    
    func removeFromSetlist(at offsets: IndexSet) {
        todaySetlistEntries.remove(atOffsets: offsets)
    }

    func removeSetlistEntries(withIDs ids: Set<UUID>) {
        todaySetlistEntries.removeAll { ids.contains($0.id) }
    }

    func clearTodaySetlist() {
        todaySetlistEntries.removeAll()
    }

    // MARK: - 原有核心：歌曲管理
    func addSong(
        title: String,
        text: String,
        fontSize: CGFloat,
        lineSpacing: CGFloat,
        shadowRadius: CGFloat = 10,
        verticalPosition: CGFloat = 0.5,
        horizontalPaddingRatio: CGFloat = 0.05,
        backgroundDimOpacity: Double = 0.0,
        horizontalAlignment: TextHorizontalAlignment = .center,
        textColor: Color
    ) {
        let uiColor = UIColor(textColor)
        var red: CGFloat = 1
        var green: CGFloat = 1
        var blue: CGFloat = 1
        var alpha: CGFloat = 1
        if !uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            red = 1
            green = 1
            blue = 1
        }
        let colorData = ColorData(r: Double(red), g: Double(green), b: Double(blue))
        
        var newSong = Song(title: title, rawText: text)
        newSong.style.fontSize = fontSize
        newSong.style.lineSpacing = lineSpacing // 存入行距
        newSong.style.shadowRadius = shadowRadius
        newSong.style.verticalPosition = verticalPosition
        newSong.style.horizontalPaddingRatio = horizontalPaddingRatio
        newSong.style.backgroundDimOpacity = backgroundDimOpacity
        newSong.style.horizontalAlignment = horizontalAlignment
        newSong.style.textColor = colorData
        newSong.parseSegments()
        
        allSongs.append(newSong)
    }

    func updateSong(_ song: Song) {
        var updated = song
        updated.parseSegments()

        if let allIndex = allSongs.firstIndex(where: { $0.id == updated.id }) {
            allSongs[allIndex] = updated
        }

        for index in todaySetlistEntries.indices where todaySetlistEntries[index].sourceSongID == updated.id {
            todaySetlistEntries[index].song = updated
        }

        if selectedSong?.id == updated.id {
            selectedSong = updated
        }
    }

    func updateSetlistSong(_ song: Song, sourceSongID: UUID) {
        var updated = song
        updated.parseSegments()
        for index in todaySetlistEntries.indices where todaySetlistEntries[index].sourceSongID == sourceSongID {
            todaySetlistEntries[index].song = updated
        }
        if let allIndex = allSongs.firstIndex(where: { $0.id == sourceSongID }) {
            var libraryCopy = updated
            libraryCopy.id = sourceSongID
            allSongs[allIndex] = libraryCopy
        }
        if selectedSong?.id == updated.id { selectedSong = updated }
    }

    func canonicalSong(for song: Song) -> Song {
        allSongs.first(where: { $0.id == song.id }) ?? song
    }
    
    
    func deleteSong(at offsets: IndexSet) {
        allSongs.remove(atOffsets: offsets)
    }

    // MARK: - 背景庫協調 API
    var activeBackgroundFolder: BackgroundFolder? { backgroundLibraryStore.activeFolder }
    var backgroundLibrary: [BackgroundItem] { backgroundLibraryStore.activeItems }
    var totalBackgroundCount: Int { backgroundLibraryStore.totalCount }

    func createBackgroundFolder(named name: String) { backgroundLibraryStore.createFolder(named: name) }
    func selectBackgroundFolder(_ folder: BackgroundFolder) { backgroundLibraryStore.selectFolder(folder) }
    func renameBackgroundFolder(_ folder: BackgroundFolder, to name: String) { backgroundLibraryStore.renameFolder(folder, to: name) }

    func renameBackground(_ background: BackgroundItem, to name: String) {
        if let updated = backgroundLibraryStore.renameItem(background, to: name), selectedBackground?.id == background.id {
            selectedBackground = updated
        }
    }

    func importBackground(from item: PhotosPickerItem, customName: String? = nil) async {
        do {
            guard let imported = try await backgroundLibraryStore.importItem(from: item, customName: customName) else { return }
            selectedBackground = imported
            updateStorageUsage()
        } catch {
            print("❌ 匯入失敗: \(error.localizedDescription)")
        }
    }

    func deleteBackground(_ item: BackgroundItem, from folderID: UUID) {
        guard let removed = backgroundLibraryStore.deleteItem(id: item.id) else { return }
        clearSelectedBackgroundIfNeeded(removed)
        updateStorageUsage()
    }

    func deleteBackground(at offsets: IndexSet) {
        let removed = backgroundLibraryStore.deleteItems(at: offsets)
        removed.forEach(clearSelectedBackgroundIfNeeded)
        updateStorageUsage()
    }

    func deleteBackgroundFolder(_ folder: BackgroundFolder) {
        let removed = backgroundLibraryStore.deleteFolder(folder)
        removed.forEach(clearSelectedBackgroundIfNeeded)
        updateStorageUsage()
    }

    func deleteBackgroundFolder(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) where backgroundFolders.indices.contains(index) {
            deleteBackgroundFolder(backgroundFolders[index])
        }
    }

    func deleteAllBackgrounds() {
        let removed = backgroundLibraryStore.deleteAll()
        removed.forEach(clearSelectedBackgroundIfNeeded)
        previousBackground = nil
        updateStorageUsage()
        updateMemoryUsage()
    }

    private func clearSelectedBackgroundIfNeeded(_ item: BackgroundItem) {
        if selectedBackground?.id == item.id { selectedBackground = nil }
        if previousBackground?.id == item.id { previousBackground = nil }
    }

    func triggerAppSlimming() {
        resourceMonitor.refreshAfterCleanup(backgroundIsActive: selectedBackground != nil)
    }
    // MARK: - 投影片協調 API
    var activeSlideFolder: SlideFolder? { slideLibraryStore.activeFolder }
    var slideLibrary: [SlideItem] { slideLibraryStore.activeSlides }
    var activeSlide: SlideItem? { isSlideBlackout ? nil : slideLibraryStore.activeSlide }

    func createSlideFolder(named name: String) {
        slideLibraryStore.createFolder(named: name)
        isSlideBlackout = false
    }

    func selectSlideFolder(_ folder: SlideFolder) {
        slideLibraryStore.selectFolder(folder)
        isSlideBlackout = false
    }

    func deleteSlideFolder(_ folder: SlideFolder) {
        slideLibraryStore.deleteFolder(folder)
        isSlideBlackout = false
        updateStorageUsage()
    }

    func importSlides(from items: [PhotosPickerItem]) async {
        await slideLibraryStore.importItems(from: items)
        isSlideBlackout = false
        updateStorageUsage()
    }

    func selectSlide(_ slide: SlideItem) {
        slideLibraryStore.select(slide)
        isSlideBlackout = false
    }

    func goToPreviousSlide() {
        slideLibraryStore.previous()
        isSlideBlackout = false
    }

    func goToNextSlide() {
        slideLibraryStore.next()
        isSlideBlackout = false
    }

    func deleteSlide(_ slide: SlideItem) {
        slideLibraryStore.delete(slide)
        updateStorageUsage()
    }

    func deleteSlides(at offsets: IndexSet) {
        slideLibraryStore.delete(at: offsets)
        updateStorageUsage()
    }

    func moveSlides(from source: IndexSet, to destination: Int) {
        slideLibraryStore.move(from: source, to: destination)
    }
    func exportPackage(format: ProjectExportFormat = .json) -> WorshipProjectDocument {
        projectPackageService.export(format: format)
    }

    func importPackage(_ package: WorshipProjectPackage) throws {
        if selectedSong == nil { selectedSong = projectPackageService.importPackage(package) }
        else { _ = projectPackageService.importPackage(package) }
    }

    func importProjectData(_ data: Data, suggestedFilename: String? = nil) throws {
        let importedSong = try projectPackageService.importData(data, suggestedFilename: suggestedFilename)
        if selectedSong == nil { selectedSong = importedSong }
    }
    func startWebTeleprompter() {
        liveOutputService.startWebTeleprompter(with: LiveSyncState(lyric: activeLyricContent, style: activeStyle))
    }

    func stopWebTeleprompter() {
        liveOutputService.stopWebTeleprompter()
    }

// MARK: - 🧹 系統深度清理 (清除幽靈暫存檔)
    func clearTempDirectory() { resourceMonitor.clearImportTemporaryFiles() }
}
