import SwiftUI
import UIKit
internal import Combine
import PhotosUI
internal import UniformTypeIdentifiers

class LyricManager: ObservableObject {
    private var isReceivingFromNetwork = false
    @Published var appRole: AppRole?
    @Published var projectionMode: ProjectionMode = .lyricsWithBackground
    
// 💡 新增：儲存與內存的顯示字串
    @Published var storageUsageString: String = "計算中..."
    @Published var memoryUsageString: String = "計算中..."
    private var memoryTimer: AnyCancellable? // 用來定時刷新內存
    
    // --- 1. 資料庫：歌詞與背景 ---
    let songLibraryStore = SongLibraryStore()
    let setlistStore = SetlistStore()
    private lazy var projectPackageService = ProjectPackageService(songStore: songLibraryStore, setlistStore: setlistStore)
    var allSongs: [Song] {
        get { songLibraryStore.songs }
        set { songLibraryStore.songs = newValue }
    }
    var todaySetlistEntries: [SetlistEntry] {
        get { setlistStore.entries }
        set { setlistStore.entries = newValue }
    }
    let backgroundLibraryStore = BackgroundLibraryStore()
    let slideLibraryStore = SlideLibraryStore()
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
    
    @Published var isSlideBlackout = false
    
    // ⭐️ 新增：今日流程與分類狀態
    enum SidebarCategory { case all, today }
    @Published var currentCategory: SidebarCategory = .today
    @Published var selectedSong: Song? // 單純紀錄選中的歌供 UI 預備，不觸發 Live 畫面
    
    @Published var activeStyle: TextSettings = TextSettings() {
        didSet {
            if !isReceivingFromNetwork {
                sendActiveState()
            }
        }
    } // 正在投影的樣式
    // ⭐️ 1. 新增：建立同步管理器
    @Published var multipeerManager = MultipeerManager()
    @Published var webServer = WebTeleprompterServer()
//    @Published var activeLyricContent: String = "" // 目前投影在銀幕上的文字內容
    // ⭐️ 2. 修改：當文字改變時，自動發送給台上的設備
    @Published var activeLyricContent: String = "" {
        didSet {
                // 傳送限制：只有在「不是」從網路接收資料時（代表是自己手動點擊歌詞），才廣播給對方
                if !isReceivingFromNetwork {
                    sendActiveState()
                }
            }
    }
    
    @Published var previousBackground: BackgroundItem? = nil
    @Published var selectedBackground: BackgroundItem? {
        didSet {
            // 邏輯：當新背景被賦值時，把舊背景存到 previousBackground
            if selectedBackground == nil {
                previousBackground = nil
            } else if let old = oldValue, old.id != selectedBackground?.id {
                previousBackground = old
            }
        }
    }
    
    // --- 3. 儲存路徑 ---
    private var songsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("songs_v2.json")
    }
    private var backgroundsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("backgrounds_v2.json")
    }
    private var backgroundFoldersURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("background_folders_v1.json")
    }
    private var slidesURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("slides_v1.json")
    }
    private var slideFoldersURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("slide_folders_v1.json")
    }
    // ⭐️ 新增 Setlist 儲存路徑
    private var setlistURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("setlist_v2.json")
    }
    // 儲存路徑
    private var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
// 💡 在變數宣告區，加上這行（用來儲存訂閱狀態）
    private var cancellables = Set<AnyCancellable>()

    init() {
        updateStorageUsage() // 💡 啟動時先算一次容量
        startMemoryMonitoring()
        clearTempDirectory()// 💡 加上這行：一打開 App 就把沒用的暫存全砍了
        // 在 LyricManager 的 init() 裡面：
        songLibraryStore.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.objectWillChange.send() } }
            .store(in: &cancellables)
        setlistStore.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.objectWillChange.send() } }
            .store(in: &cancellables)
        backgroundLibraryStore.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.objectWillChange.send() } }
            .store(in: &cancellables)
        slideLibraryStore.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.objectWillChange.send() } }
            .store(in: &cancellables)
        multipeerManager.onReceivedData = { [weak self] data in
            self?.receive(data)
        }
// 轉發機制：
        multipeerManager.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.objectWillChange.send() // 當內層變動，觸發外層刷新
                }
            }
            .store(in: &cancellables)

        webServer.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.objectWillChange.send()
                }
            }
            .store(in: &cancellables)
    }

    func setRole(_ role: AppRole) {
        appRole = role
        switch role {
        case .broadcaster:
            multipeerManager.startConnection(role: .broadcaster)
        case .teleprompter:
            multipeerManager.startConnection(role: .receiver)
        }
    }

    func leaveCurrentRole() {
        appRole = nil
        multipeerManager.stopAll()
    }

    private func sendActiveState() {
        let state = LiveSyncState(lyric: activeLyricContent, style: activeStyle)
        webServer.publish(state)

        guard appRole == .broadcaster || multipeerManager.connectionRole == .broadcaster else { return }
        multipeerManager.send(state: state)
    }

    private func receive(_ data: Data) {
        isReceivingFromNetwork = true
        defer { isReceivingFromNetwork = false }

        if let state = try? JSONDecoder().decode(LiveSyncState.self, from: data) {
            activeStyle = state.style
            activeLyricContent = state.lyric
            return
        }

        if let receivedText = String(data: data, encoding: .utf8) {
            activeLyricContent = receivedText
        }
    }
// MARK: - 🗑️ 修正版：實體物理刪除背景
    // 💡 同時刪除硬碟實體檔案、清空記憶體播放器、並從對應的資料夾陣列中移除
    // MARK: - 📊 效能與內存監測工具
    
    /// 核心功能：計算沙盒 Documents 資料夾的總大小
    func updateStorageUsage() {
        let fileManager = FileManager.default
        do {
            let fileURLs = try fileManager.contentsOfDirectory(at: documentsDirectory, includingPropertiesForKeys: [.fileSizeKey], options: [])
            var totalSize: Int64 = 0
            for fileURL in fileURLs {
                let resourceValues = try fileURL.resourceValues(forKeys: [.fileSizeKey])
                if let fileSize = resourceValues.fileSize {
                    totalSize += Int64(fileSize)
                }
            }
            let formatter = ByteCountFormatter()
            formatter.allowedUnits = [.useMB, .useGB]
            formatter.countStyle = .file
            
            DispatchQueue.main.async {
                self.storageUsageString = formatter.string(fromByteCount: totalSize)
            }
        } catch {
            print("❌ 計算硬碟空間失敗: \(error)")
        }
    }
    
    /// 核心功能：每 2 秒抓取一次 iOS 系統分配給此 App 的真實執行內存 (RAM)
    private func startMemoryMonitoring() {
        memoryTimer = Timer.publish(every: 2.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.updateMemoryUsage()
            }
    }
    
    private func updateMemoryUsage() {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info_data_t>.size / MemoryLayout<integer_t>.size)
        
        let kerr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        
        if kerr == KERN_SUCCESS {
            let usedBytes = Double(info.resident_size)
            let usedMB = usedBytes / 1024.0 / 1024.0
            DispatchQueue.main.async {
                self.memoryUsageString = String(format: "%.1f MB", usedMB)
            }
        }
    }
    // 💡 3. 刪除「整個背景資料夾」時，一併刪除裡面的所有檔案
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
        // 1. 執行物理刪除暫存垃圾
        clearTempDirectory()
        
        // 2. 強制系統做一次記憶體垃圾回收（有助於降低 RAM 數字）
        // iOS 沒有手動 GC，但我們可以透過清空沒用到的緩存間接釋放
        if selectedBackground == nil {
            // 如果當前沒播背景，通知系統釋放一些記憶體
            URLCache.shared.removeAllCachedResponses()
        }
        
        // 3. ⭐️ 關鍵：不等定時器，點擊的「當下」立刻強制計算最新數據
        updateStorageUsage()
        updateMemoryUsage()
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
        webServer.start(initialState: LiveSyncState(lyric: activeLyricContent, style: activeStyle))
    }

    func stopWebTeleprompter() {
        webServer.stop()
    }

    // MARK: - 永久化存取
    func clearTempDirectory() {
        let tempDirectory = FileManager.default.temporaryDirectory
        do {
            let tempFiles = try FileManager.default.contentsOfDirectory(at: tempDirectory, includingPropertiesForKeys: nil, options: [])
            for file in tempFiles {
                try FileManager.default.removeItem(at: file)
                print("🧹 成功清除殘留暫存檔：\(file.lastPathComponent)")
            }
        } catch {
            print("❌ 清除暫存檔失敗：\(error)")
        }
    }
}
