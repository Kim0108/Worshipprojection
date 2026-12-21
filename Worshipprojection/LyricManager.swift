import SwiftUI
import UIKit
internal import Combine
import PhotosUI
import PDFKit
internal import UniformTypeIdentifiers

class LyricManager: ObservableObject {
    private var isReceivingFromNetwork = false
    @Published var appRole: AppRole?
    @Published var projectionMode: ProjectionMode = .lyricsWithBackground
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
    let slideLibraryStore = SlideLibraryStore()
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
    // --- 3. 儲存路徑 ---
    private var songsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("songs_v2.json")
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
        slideLibraryStore.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.objectWillChange.send() } }
            .store(in: &cancellables)
        // 在 LyricManager 的 init() 裡面：
        songLibraryStore.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.objectWillChange.send() } }
            .store(in: &cancellables)
        setlistStore.objectWillChange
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
    // MARK: - ⭐️ 今日流程管理邏輯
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
        transitionDuration: Double = 0.12,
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
        newSong.style.transitionDuration = transitionDuration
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

    // MARK: - 投影片管理

    var activeSlideFolder: SlideFolder? { slideLibraryStore.activeFolder }
    var slideLibrary: [SlideItem] { slideLibraryStore.activeSlides }
    var activeSlide: SlideItem? { isSlideBlackout ? nil : slideLibraryStore.activeSlide }

    private var activeSlideFolderIndex: Int? {
        if let id = activeSlideFolderID,
           let index = slideFolders.firstIndex(where: { $0.id == id }) { return index }
        return slideFolders.indices.first
    }

    private func ensureSlideFolder() -> Int {
        if let index = activeSlideFolderIndex {
            if activeSlideFolderID == nil { activeSlideFolderID = slideFolders[index].id }
            return index
        }
        slideLibraryStore.createFolder(named: "預設簡報")
        return 0
    }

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
    }

    func renameSlideFolder(_ folder: SlideFolder, to name: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty,
              let index = slideFolders.firstIndex(where: { $0.id == folder.id }) else { return }
        slideFolders[index].name = trimmedName
    }

    func importSlides(from items: [PhotosPickerItem]) async {
        await slideLibraryStore.importItems(from: items)
        isSlideBlackout = false
    }

    func importPDFSlides(from url: URL) async throws {
        let data = try Data(contentsOf: url)
        guard let document = PDFDocument(data: data) else {
            throw CocoaError(.fileReadCorruptFile)
        }

        let baseName = url.deletingPathExtension().lastPathComponent
        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex),
                  let jpegData = renderPDFPageAsJPEG(page) else { continue }

            let id = UUID().uuidString
            let fileName = "slide_pdf_\(id).jpg"
            let destination = documentsDirectory.appendingPathComponent(fileName)
            try jpegData.write(to: destination)

            await MainActor.run {
                let folderIndex = self.ensureSlideFolder()
                let slide = SlideItem(
                    fileName: fileName,
                    displayName: "\(baseName) \(pageIndex + 1)"
                )
                self.slideFolders[folderIndex].slides.append(slide)
                if self.slideFolders[folderIndex].slides.count == 1 {
                    self.activeSlideIndex = 0
                }
                self.isSlideBlackout = false
            }
        }
    }

    private func renderPDFPageAsJPEG(_ page: PDFPage) -> Data? {
        let pageBounds = page.bounds(for: .mediaBox)
        guard pageBounds.width > 0, pageBounds.height > 0 else { return nil }

        let maxPixelSide: CGFloat = 1920
        let scale = min(maxPixelSide / max(pageBounds.width, pageBounds.height), 3.0)
        let targetSize = CGSize(width: pageBounds.width * scale, height: pageBounds.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let image = renderer.image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: targetSize))

            let cgContext = context.cgContext
            cgContext.saveGState()
            cgContext.translateBy(x: 0, y: targetSize.height)
            cgContext.scaleBy(x: scale, y: -scale)
            cgContext.translateBy(x: -pageBounds.minX, y: -pageBounds.minY)
            page.draw(with: .mediaBox, to: cgContext)
            cgContext.restoreGState()
        }

        return image.jpegData(compressionQuality: 0.9)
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
    }

    func renameSlide(_ slide: SlideItem, to name: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty,
              let folderIndex = activeSlideFolderIndex,
              let index = slideFolders[folderIndex].slides.firstIndex(where: { $0.id == slide.id }) else { return }
        slideFolders[folderIndex].slides[index].displayName = trimmedName
    }

    func deleteSlides(at offsets: IndexSet) {
        slideLibraryStore.delete(at: offsets)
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

}
