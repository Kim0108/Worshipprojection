import SwiftUI
import UIKit
internal import Combine
import PhotosUI

class LyricManager: ObservableObject {
    @Published var appRole: AppRole?
    let projectionStateStore = ProjectionStateStore()
    let liveOutputService = LiveOutputService()
    var projectionMode: ProjectionMode {
        get { projectionStateStore.projectionMode }
        set { projectionStateStore.projectionMode = newValue }
    }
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
    
    var isSlideBlackout: Bool {
        get { projectionStateStore.isSlideBlackout }
        set { projectionStateStore.isSlideBlackout = newValue }
    }
    
    // ⭐️ 新增：今日流程與分類狀態
    enum SidebarCategory { case all, today }
    @Published var currentCategory: SidebarCategory = .today
    @Published var selectedSong: Song? // 單純紀錄選中的歌供 UI 預備，不觸發 Live 畫面
    
    var activeStyle: TextSettings {
        get { projectionStateStore.activeStyle }
        set { projectionStateStore.activeStyle = newValue }
    }
    var activeLyricContent: String {
        get { projectionStateStore.activeLyricContent }
        set { projectionStateStore.activeLyricContent = newValue }
    }
    var multipeerManager: MultipeerManager { liveOutputService.multipeerManager }
    var webServer: WebTeleprompterServer { liveOutputService.webServer }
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
        projectionStateStore.onStateChanged = { [weak self] state in
            self?.liveOutputService.publish(state)
        }
        liveOutputService.onReceivedState = { [weak self] state in
            self?.projectionStateStore.applyRemote(state)
        }
        liveOutputService.onReceivedLegacyText = { [weak self] text in
            guard let self else { return }
            self.projectionStateStore.applyRemote(LiveSyncState(lyric: text, style: self.activeStyle))
        }
        projectionStateStore.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.objectWillChange.send() } }
            .store(in: &cancellables)
        liveOutputService.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.objectWillChange.send() } }
            .store(in: &cancellables)
    }

    func setRole(_ role: AppRole) {
        appRole = role
        liveOutputService.setRole(role)
    }

    func leaveCurrentRole() {
        appRole = nil
        liveOutputService.leaveRole()
    }

    func setBroadcasting(_ enabled: Bool) {
        liveOutputService.setBroadcasting(enabled)
    }

    // MARK: - ⭐️ 今日流程管理邏輯
    func addToSetlist(_ song: Song) {
        setlistStore.append(canonicalSong(for: song))
    }
    
    func removeFromSetlist(at offsets: IndexSet) {
        setlistStore.remove(at: offsets)
    }

    func removeSetlistEntries(withIDs ids: Set<UUID>) {
        setlistStore.remove(withIDs: ids)
    }

    func moveSetlistEntries(from source: IndexSet, to destination: Int) {
        setlistStore.move(from: source, to: destination)
    }

    func clearTodaySetlist() {
        setlistStore.clear()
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
        textColor: Color,
        folderID: UUID? = nil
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
        if let folderID { songLibraryStore.moveSongs([newSong.id], to: folderID) }
    }

    func updateSong(_ song: Song) {
        var updated = song
        updated.parseSegments()

        songLibraryStore.updateExisting(updated, sourceID: updated.id)
        setlistStore.updateSnapshots(sourceSongID: updated.id, with: updated)

        if selectedSong?.id == updated.id {
            selectedSong = updated
        }
    }

    func updateSetlistSong(_ song: Song, sourceSongID: UUID) {
        var updated = song
        updated.parseSegments()
        setlistStore.updateSnapshots(sourceSongID: sourceSongID, with: updated)
        songLibraryStore.updateExisting(updated, sourceID: sourceSongID)
        if selectedSong?.id == updated.id { selectedSong = updated }
    }

    func canonicalSong(for song: Song) -> Song {
        songLibraryStore.song(withID: song.id) ?? song
    }
    
    
    func deleteSong(at offsets: IndexSet) {
        allSongs.remove(atOffsets: offsets)
    }

    // MARK: - 投影片管理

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
    }

    func renameSlideFolder(_ folder: SlideFolder, to name: String) {
        slideLibraryStore.renameFolder(folder, to: name)
    }

    func importSlides(from items: [PhotosPickerItem]) async {
        await slideLibraryStore.importItems(from: items)
        isSlideBlackout = false
    }

    func importPDFSlides(from url: URL) async throws {
        if try await slideLibraryStore.importPDF(from: url) {
            isSlideBlackout = false
        }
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
        slideLibraryStore.rename(slide, to: name)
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
        liveOutputService.startWebTeleprompter(with: LiveSyncState(lyric: activeLyricContent, style: activeStyle))
    }

    func stopWebTeleprompter() {
        liveOutputService.stopWebTeleprompter()
    }

}
