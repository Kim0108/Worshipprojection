import Foundation
internal import Combine
import SwiftUI
import PhotosUI
import UIKit
import PDFKit

/// Owns slide catalog metadata and migrates the original flat catalog on first load.
final class SlideLibraryStore: ObservableObject {
    @Published var folders: [SlideFolder] = [] {
        didSet { save() }
    }
    @Published var activeFolderID: UUID?
    @Published var activeIndex = 0

    private let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private var foldersURL: URL { documents.appendingPathComponent("slide_folders_v1.json") }
    private var legacyURL: URL { documents.appendingPathComponent("slides_v1.json") }

    init() {
        if let data = try? Data(contentsOf: foldersURL),
           let decoded = try? JSONDecoder().decode([SlideFolder].self, from: data) {
            folders = decoded
            activeFolderID = decoded.first?.id
            return
        }
        if let data = try? Data(contentsOf: legacyURL),
           let slides = try? JSONDecoder().decode([SlideItem].self, from: data) {
            folders = [SlideFolder(name: "預設簡報", slides: slides)]
            activeFolderID = folders.first?.id
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(folders) else { return }
        try? data.write(to: foldersURL, options: .atomic)
    }

    var activeFolder: SlideFolder? {
        guard let index = activeFolderIndex else { return nil }
        return folders[index]
    }
    var activeSlides: [SlideItem] { activeFolder?.slides ?? [] }
    var activeSlide: SlideItem? { activeSlides.indices.contains(activeIndex) ? activeSlides[activeIndex] : nil }

    private var activeFolderIndex: Int? {
        if let activeFolderID, let index = folders.firstIndex(where: { $0.id == activeFolderID }) { return index }
        return folders.indices.first
    }

    private func ensureFolder() -> Int {
        if let index = activeFolderIndex {
            if activeFolderID == nil { activeFolderID = folders[index].id }
            return index
        }
        let folder = SlideFolder(name: "預設簡報")
        folders.append(folder)
        activeFolderID = folder.id
        activeIndex = 0
        return folders.count - 1
    }

    func createFolder(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = SlideFolder(name: trimmed.isEmpty ? "新簡報" : trimmed)
        folders.append(folder)
        activeFolderID = folder.id
        activeIndex = 0
    }

    func selectFolder(_ folder: SlideFolder) {
        guard folders.contains(where: { $0.id == folder.id }) else { return }
        activeFolderID = folder.id
        activeIndex = 0
    }

    func renameFolder(_ folder: SlideFolder, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = folders.firstIndex(where: { $0.id == folder.id }) else { return }
        folders[index].name = name
    }

    func rename(_ slide: SlideItem, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let folderIndex = activeFolderIndex,
              let index = folders[folderIndex].slides.firstIndex(where: { $0.id == slide.id }) else { return }
        folders[folderIndex].slides[index].displayName = name
    }

    func deleteFolder(_ folder: SlideFolder) {
        guard let index = folders.firstIndex(where: { $0.id == folder.id }) else { return }
        for slide in folders[index].slides { try? FileManager.default.removeItem(at: documents.appendingPathComponent(slide.fileName)) }
        folders.remove(at: index)
        if folders.isEmpty { activeFolderID = nil; activeIndex = 0 }
        else { activeFolderID = folders[min(index, folders.count - 1)].id; activeIndex = 0 }
    }

    func importItems(from items: [PhotosPickerItem]) async {
        for item in items {
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data),
                      let jpeg = image.jpegData(compressionQuality: 0.85) else { continue }
                let fileName = "slide_\(UUID().uuidString).jpg"
                try jpeg.write(to: documents.appendingPathComponent(fileName), options: .atomic)
                let index = ensureFolder()
                let slide = SlideItem(fileName: fileName, displayName: "投影片 \(folders[index].slides.count + 1)")
                folders[index].slides.append(slide)
                if folders[index].slides.count == 1 { activeIndex = 0 }
            } catch {
                print("❌ 投影片匯入失敗: \(error.localizedDescription)")
            }
        }
    }

    func importPDF(from url: URL) async throws -> Bool {
        let data = try Data(contentsOf: url)
        guard let document = PDFDocument(data: data) else {
            throw CocoaError(.fileReadCorruptFile)
        }

        let baseName = url.deletingPathExtension().lastPathComponent
        var imported = false
        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex),
                  let jpegData = renderPDFPageAsJPEG(page) else { continue }

            let id = UUID().uuidString
            let fileName = "slide_pdf_\(id).jpg"
            let destination = documents.appendingPathComponent(fileName)
            try jpegData.write(to: destination)

            await MainActor.run {
                let folderIndex = self.ensureFolder()
                let slide = SlideItem(
                    fileName: fileName,
                    displayName: "\(baseName) \(pageIndex + 1)"
                )
                self.folders[folderIndex].slides.append(slide)
                if self.folders[folderIndex].slides.count == 1 {
                    self.activeIndex = 0
                }
            }
            imported = true
        }
        return imported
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

    func select(_ slide: SlideItem) {
        guard let index = activeSlides.firstIndex(where: { $0.id == slide.id }) else { return }
        activeIndex = index
    }

    func previous() { guard !activeSlides.isEmpty else { return }; activeIndex = max(activeIndex - 1, 0) }
    func next() { guard !activeSlides.isEmpty else { return }; activeIndex = min(activeIndex + 1, activeSlides.count - 1) }

    func delete(_ slide: SlideItem) {
        guard let folderIndex = activeFolderIndex,
              let index = folders[folderIndex].slides.firstIndex(where: { $0.id == slide.id }) else { return }
        try? FileManager.default.removeItem(at: documents.appendingPathComponent(slide.fileName))
        folders[folderIndex].slides.remove(at: index)
        activeIndex = min(activeIndex, max(activeSlides.count - 1, 0))
    }

    func delete(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) where activeSlides.indices.contains(index) { delete(activeSlides[index]) }
    }

    func move(from source: IndexSet, to destination: Int) {
        guard let folderIndex = activeFolderIndex else { return }
        let selectedID = activeSlide?.id
        folders[folderIndex].slides.move(fromOffsets: source, toOffset: destination)
        if let selectedID, let index = folders[folderIndex].slides.firstIndex(where: { $0.id == selectedID }) { activeIndex = index }
        else { activeIndex = min(activeIndex, max(activeSlides.count - 1, 0)) }
    }
}
