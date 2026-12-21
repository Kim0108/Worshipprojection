import Foundation
import Combine
import PhotosUI
import UIKit

/// Owns background catalog metadata and migrates the original flat catalog on first load.
final class BackgroundLibraryStore: ObservableObject {
    @Published var folders: [BackgroundFolder] = [] {
        didSet { save() }
    }
    @Published var activeFolderID: UUID?

    private let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private var foldersURL: URL { documents.appendingPathComponent("background_folders_v1.json") }
    private var legacyURL: URL { documents.appendingPathComponent("backgrounds_v2.json") }

    init() {
        if let data = try? Data(contentsOf: foldersURL),
           let decoded = try? JSONDecoder().decode([BackgroundFolder].self, from: data) {
            folders = decoded
            activeFolderID = decoded.first?.id
            return
        }
        if let data = try? Data(contentsOf: legacyURL),
           let backgrounds = try? JSONDecoder().decode([BackgroundItem].self, from: data) {
            folders = [BackgroundFolder(name: "預設背景", backgrounds: backgrounds)]
            activeFolderID = folders.first?.id
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(folders) else { return }
        try? data.write(to: foldersURL, options: .atomic)
    }

    var activeFolder: BackgroundFolder? {
        guard let index = activeFolderIndex else { return nil }
        return folders[index]
    }

    var activeItems: [BackgroundItem] { activeFolder?.backgrounds ?? [] }
    var totalCount: Int { folders.reduce(0) { $0 + $1.backgrounds.count } }

    private var activeFolderIndex: Int? {
        if let activeFolderID, let index = folders.firstIndex(where: { $0.id == activeFolderID }) { return index }
        return folders.indices.first
    }

    private func ensureFolder() -> Int {
        if let index = activeFolderIndex {
            if activeFolderID == nil { activeFolderID = folders[index].id }
            return index
        }
        let folder = BackgroundFolder(name: "預設背景")
        folders.append(folder)
        activeFolderID = folder.id
        return folders.count - 1
    }

    func createFolder(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = BackgroundFolder(name: trimmed.isEmpty ? "新背景資料夾" : trimmed)
        folders.append(folder)
        activeFolderID = folder.id
    }

    func selectFolder(_ folder: BackgroundFolder) {
        guard folders.contains(where: { $0.id == folder.id }) else { return }
        activeFolderID = folder.id
    }

    func renameFolder(_ folder: BackgroundFolder, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = folders.firstIndex(where: { $0.id == folder.id }) else { return }
        folders[index].name = trimmed
    }

    func renameItem(_ item: BackgroundItem, to name: String) -> BackgroundItem? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        for folderIndex in folders.indices {
            if let itemIndex = folders[folderIndex].backgrounds.firstIndex(where: { $0.id == item.id }) {
                folders[folderIndex].backgrounds[itemIndex].displayName = trimmed
                return folders[folderIndex].backgrounds[itemIndex]
            }
        }
        return nil
    }

    func importItem(from item: PhotosPickerItem, customName: String?) async throws -> BackgroundItem? {
        let isVideo = item.supportedContentTypes.contains { type in
            type.conforms(to: .movie) || type.conforms(to: .video) || type.conforms(to: .quickTimeMovie) || type.conforms(to: .mpeg4Movie)
        }
        let id = UUID().uuidString
        let fileName: String
        if isVideo {
            guard let video = try await item.loadTransferable(type: VideoPickerTransferable.self) else { return nil }
            defer { try? FileManager.default.removeItem(at: video.url) }
            fileName = "bg_video_\(id).\(video.url.pathExtension)"
            try FileManager.default.copyItem(at: video.url, to: documents.appendingPathComponent(fileName))
        } else {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data),
                  let jpeg = image.jpegData(compressionQuality: 0.7) else { return nil }
            fileName = "bg_img_\(id).jpg"
            try jpeg.write(to: documents.appendingPathComponent(fileName), options: .atomic)
        }
        let trimmed = customName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let newItem = BackgroundItem(fileName: fileName, displayName: trimmed.isEmpty ? (isVideo ? "新影片背景" : "新圖片背景") : trimmed, isVideo: isVideo)
        let folderIndex = ensureFolder()
        folders[folderIndex].backgrounds.append(newItem)
        return newItem
    }

    @discardableResult
    func deleteItem(id: UUID) -> BackgroundItem? {
        for folderIndex in folders.indices {
            guard let itemIndex = folders[folderIndex].backgrounds.firstIndex(where: { $0.id == id }) else { continue }
            let removed = folders[folderIndex].backgrounds.remove(at: itemIndex)
            try? FileManager.default.removeItem(at: documents.appendingPathComponent(removed.fileName))
            return removed
        }
        return nil
    }

    func deleteItems(at offsets: IndexSet) -> [BackgroundItem] {
        guard let folderIndex = activeFolderIndex else { return [] }
        let items = offsets.compactMap { folders[folderIndex].backgrounds.indices.contains($0) ? folders[folderIndex].backgrounds[$0] : nil }
        for item in items { try? FileManager.default.removeItem(at: documents.appendingPathComponent(item.fileName)) }
        for offset in offsets.sorted(by: >) where folders[folderIndex].backgrounds.indices.contains(offset) {
            folders[folderIndex].backgrounds.remove(at: offset)
        }
        return items
    }

    func deleteFolder(_ folder: BackgroundFolder) -> [BackgroundItem] {
        guard let index = folders.firstIndex(where: { $0.id == folder.id }) else { return [] }
        let removed = folders[index].backgrounds
        for item in removed { try? FileManager.default.removeItem(at: documents.appendingPathComponent(item.fileName)) }
        folders.remove(at: index)
        if folders.isEmpty { activeFolderID = nil }
        else { activeFolderID = folders[min(index, folders.count - 1)].id }
        return removed
    }

    func deleteAll() -> [BackgroundItem] {
        let removed = folders.flatMap(\.backgrounds)
        for item in removed { try? FileManager.default.removeItem(at: documents.appendingPathComponent(item.fileName)) }
        folders.removeAll()
        activeFolderID = nil
        return removed
    }
}
