import SwiftUI
import AppKit
import PDFKit
internal import UniformTypeIdentifiers
internal import Combine

@MainActor
final class MacConsoleModel: ObservableObject {
    let songs = SongLibraryStore()
    let setlist = SetlistStore()
    let transition = BackgroundTransitionStore()
    let playback = BackgroundPlaybackCoordinator()
    let liveOutput = LiveOutputService()
    var web: WebTeleprompterServer { liveOutput.webServer }
    let output = MacProjectionWindow()

    @Published var mode: ProjectionMode = .lyricsWithBackground
    @Published var liveText = ""
    @Published var liveStyle = TextSettings()
    @Published var blackout = false
    @Published var backgrounds: [BackgroundFolder] = [] { didSet { save(backgrounds, as: "background_folders_v1.json") } }
    @Published var slides: [SlideFolder] = [] { didSet { save(slides, as: "slide_folders_v1.json") } }
    @Published var selectedBackground: BackgroundItem? {
        didSet { transition.transition(from: oldValue, to: selectedBackground) }
    }
    @Published var backgroundFolderID: UUID?
    @Published var slideFolderID: UUID?
    @Published var slideIndex = 0
    @Published var screenID: NSNumber?
    @Published var screens: [NSScreen] = []
    @Published var projectionOpen = false
    @Published var webStatus = ""
    @Published var errorMessage: String?
    private var subscriptions = Set<AnyCancellable>()
    private var screenObserver: NSObjectProtocol?
    private var keyMonitor: Any?

    private var documents: URL {
        ProjectStorage.directory
    }

    init() {
        try? FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        backgrounds = load([BackgroundFolder].self, from: "background_folders_v1.json") ?? []
        slides = load([SlideFolder].self, from: "slide_folders_v1.json") ?? []
        slideFolderID = slides.first?.id
        backgroundFolderID = backgrounds.first?.id
        for publisher in [songs.objectWillChange, setlist.objectWillChange] {
            publisher.sink { [weak self] _ in
                DispatchQueue.main.async { self?.objectWillChange.send() }
            }.store(in: &subscriptions)
        }
        transition.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.objectWillChange.send() }
        }.store(in: &subscriptions)
        liveOutput.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.objectWillChange.send() }
        }.store(in: &subscriptions)
        output.onClose = { [weak self] in self?.projectionOpen = false }
        refreshScreens()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshScreens() }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.mode == .slides,
                      !(NSApp.keyWindow?.firstResponder is NSTextView),
                      event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
                switch event.keyCode {
                case 123, 126: self.step(-1); return true
                case 124, 125: self.step(1); return true
                default: return false
                }
            }
            return handled ? nil : event
        }
    }

    deinit {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    }

    private func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = try? Data(contentsOf: documents.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func save<T: Encodable>(_ value: T, as name: String) {
        do {
            try JSONEncoder().encode(value).write(to: documents.appendingPathComponent(name), options: .atomic)
        } catch { errorMessage = error.localizedDescription }
    }

    func take(_ segment: LyricSegment, from song: Song) {
        mode = .lyricsWithBackground
        liveStyle = song.style
        liveText = segment.content
        blackout = false
        publish()
    }

    func publish() {
        liveOutput.publish(LiveSyncState(lyric: blackout || mode == .slides ? "" : liveText, style: liveStyle))
    }

    func toggleBlackout() {
        blackout.toggle()
        publish()
    }

    func toggleSync() {
        if liveOutput.multipeerManager.isActive { liveOutput.leaveRole() }
        else { liveOutput.setRole(.broadcaster); publish() }
    }

    func toggleWeb() {
        if web.isRunning {
            web.stop()
        } else {
            web.start(initialState: LiveSyncState(lyric: blackout || mode == .slides ? "" : liveText, style: liveStyle))
        }
    }

    var activeSlides: [SlideItem] {
        slides.first { $0.id == slideFolderID }?.slides ?? []
    }

    var activeSlide: SlideItem? {
        activeSlides.indices.contains(slideIndex) ? activeSlides[slideIndex] : nil
    }

    func selectSlide(_ index: Int) {
        guard activeSlides.indices.contains(index) else { return }
        slideIndex = index
        mode = .slides
        blackout = false
        publish()
    }

    func step(_ delta: Int) {
        guard mode == .slides, !activeSlides.isEmpty else { return }
        selectSlide(min(max(slideIndex + delta, 0), activeSlides.count - 1))
    }

    func importProject(_ url: URL) throws {
        try withAccess(url) {
            let service = ProjectPackageService(songStore: songs, setlistStore: setlist)
            _ = try service.importData(Data(contentsOf: url), suggestedFilename: url.lastPathComponent)
        }
    }

    func exportProject(_ format: ProjectExportFormat) -> WorshipProjectDocument {
        ProjectPackageService(songStore: songs, setlistStore: setlist).export(format: format)
    }

    func importMedia(_ urls: [URL], asSlides: Bool) {
        for url in urls {
            do {
                try withAccess(url) {
                    if asSlides && url.pathExtension.lowercased() == "pdf" {
                        try importPDF(url)
                    } else {
                        let types = try url.resourceValues(forKeys: [.contentTypeKey]).contentType
                        let video = types?.conforms(to: .movie) == true
                        guard types?.conforms(to: .image) == true || (!asSlides && video) else {
                            throw CocoaError(.fileReadUnsupportedScheme)
                        }
                        let name = "\(asSlides ? "slide" : "bg")_\(UUID().uuidString).\(url.pathExtension)"
                        try FileManager.default.copyItem(at: url, to: documents.appendingPathComponent(name))
                        if asSlides {
                            appendSlide(fileName: name, title: url.deletingPathExtension().lastPathComponent)
                        } else {
                            if backgrounds.isEmpty { backgrounds.append(BackgroundFolder(name: "預設背景")) }
                            let index = backgrounds.firstIndex { $0.id == backgroundFolderID } ?? 0
                            backgroundFolderID = backgrounds[index].id
                            backgrounds[index].backgrounds.append(BackgroundItem(fileName: name, displayName: url.deletingPathExtension().lastPathComponent, isVideo: video))
                        }
                    }
                }
            } catch { errorMessage = "\(url.lastPathComponent) — \(error.localizedDescription)" }
        }
    }

    private func withAccess<T>(_ url: URL, _ body: () throws -> T) rethrows -> T {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        return try body()
    }

    private func importPDF(_ url: URL) throws {
        guard let pdf = PDFDocument(url: url) else { throw CocoaError(.fileReadCorruptFile) }
        for index in 0..<pdf.pageCount {
            guard let page = pdf.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox).size
            guard bounds.width > 0, bounds.height > 0 else { continue }
            let scale = min(1920 / max(bounds.width, bounds.height), 3)
            let image = page.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
            guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
                  let data = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.9]) else { continue }
            let name = "slide_pdf_\(UUID().uuidString).jpg"
            try data.write(to: documents.appendingPathComponent(name), options: .atomic)
            appendSlide(fileName: name, title: "\(url.deletingPathExtension().lastPathComponent) \(index + 1)")
        }
    }

    func appendSlide(fileName: String, title: String) {
        if slides.isEmpty {
            slides.append(SlideFolder(name: "預設簡報"))
            slideFolderID = slides.first?.id
        }
        let index = slides.firstIndex { $0.id == slideFolderID } ?? 0
        slides[index].slides.append(SlideItem(fileName: fileName, displayName: title))
    }

    func createSlideFolder(_ name: String) {
        let folder = SlideFolder(name: name.isEmpty ? "新簡報" : name)
        slides.append(folder)
        slideFolderID = folder.id
        slideIndex = 0
    }

    func createBackgroundFolder(_ name: String) {
        let folder = BackgroundFolder(name: name.isEmpty ? "新背景資料夾" : name)
        backgrounds.append(folder)
        backgroundFolderID = folder.id
    }

    func removeBackground(_ id: UUID, from folderID: UUID) {
        guard let folder = backgrounds.firstIndex(where: { $0.id == folderID }),
              let index = backgrounds[folder].backgrounds.firstIndex(where: { $0.id == id }) else { return }
        let item = backgrounds[folder].backgrounds[index]
        if selectedBackground?.id == id { selectedBackground = nil }
        backgrounds[folder].backgrounds.remove(at: index)
        do { try FileManager.default.removeItem(at: item.fileURL) }
        catch { errorMessage = error.localizedDescription }
    }

    func removeSlide(_ id: UUID) {
        guard let folder = slides.firstIndex(where: { $0.id == slideFolderID }),
              let index = slides[folder].slides.firstIndex(where: { $0.id == id }) else { return }
        let item = slides[folder].slides.remove(at: index)
        slideIndex = min(slideIndex, max(activeSlides.count - 1, 0))
        do { try FileManager.default.removeItem(at: item.fileURL) }
        catch { errorMessage = error.localizedDescription }
    }

    func moveSlides(from source: IndexSet, to destination: Int) {
        guard let index = slides.firstIndex(where: { $0.id == slideFolderID }) else { return }
        let selected = activeSlide?.id
        slides[index].slides.move(fromOffsets: source, toOffset: destination)
        slideIndex = slides[index].slides.firstIndex { $0.id == selected } ?? 0
    }

    func refreshScreens() {
        screens = NSScreen.screens
        if let screenID, let screen = screens.first(where: { Self.id(for: $0) == screenID }) {
            if projectionOpen { output.resize(to: screen) }
        } else {
            if projectionOpen { output.close() }
            screenID = screens.dropFirst().first.map(Self.id(for:))
        }
    }

    static func id(for screen: NSScreen) -> NSNumber {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber ?? 0
    }

    func openProjection() {
        guard let screenID, let screen = screens.first(where: { Self.id(for: $0) == screenID }) else {
            errorMessage = "請先在 macOS 顯示器設定連接延伸顯示器，再選擇投影螢幕。"
            return
        }
        output.open(on: screen, content: MacProjectionView(console: self, display: .external))
        projectionOpen = true
    }
}
