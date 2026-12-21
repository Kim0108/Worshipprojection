import SwiftUI
import PhotosUI
import UIKit
import AVFoundation

struct BackgroundLibraryPanel: View {
    @ObservedObject var backgroundManager: BackgroundManager
    private static let thumbnailCache = NSCache<NSURL, UIImage>()

    @State private var selectedPhotosItems: [PhotosPickerItem] = []
    @State private var showingNewBackgroundFolderAlert = false
    @State private var newBackgroundFolderName = ""
    @State private var renamingBackground: BackgroundItem?
    @State private var backgroundRenameText = ""
    @State private var renamingBackgroundFolder: BackgroundFolder?
    @State private var backgroundFolderRenameText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            header
            backgroundFolderStrip
            backgroundGrid
        }
        .background(Color(UIColor.secondarySystemBackground))
        .onChange(of: selectedPhotosItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            Task {
                for item in newItems {
                    await backgroundManager.importBackground(from: item)
                }
                selectedPhotosItems = []
            }
        }
        .alert("新增背景資料夾", isPresented: $showingNewBackgroundFolderAlert) {
            TextField("例如：第一堂背景", text: $newBackgroundFolderName)
            Button("建立") {
                backgroundManager.createBackgroundFolder(named: newBackgroundFolderName)
                newBackgroundFolderName = ""
            }
            Button("取消", role: .cancel) {
                newBackgroundFolderName = ""
            }
        } message: {
            Text("不同聚會或不同主題的背景可以分開整理。")
        }
        .alert("重新命名背景", isPresented: Binding(
            get: { renamingBackground != nil },
            set: { if !$0 { renamingBackground = nil } }
        )) {
            TextField("背景名稱", text: $backgroundRenameText)
            Button("儲存") {
                if let renamingBackground {
                    backgroundManager.renameBackground(renamingBackground, to: backgroundRenameText)
                }
                renamingBackground = nil
                backgroundRenameText = ""
            }
            Button("取消", role: .cancel) {
                renamingBackground = nil
                backgroundRenameText = ""
            }
        }
        .alert("重新命名背景資料夾", isPresented: Binding(
            get: { renamingBackgroundFolder != nil },
            set: { if !$0 { renamingBackgroundFolder = nil } }
        )) {
            TextField("資料夾名稱", text: $backgroundFolderRenameText)
            Button("儲存") {
                if let renamingBackgroundFolder {
                    backgroundManager.renameBackgroundFolder(renamingBackgroundFolder, to: backgroundFolderRenameText)
                }
                renamingBackgroundFolder = nil
                backgroundFolderRenameText = ""
            }
            Button("取消", role: .cancel) {
                renamingBackgroundFolder = nil
                backgroundFolderRenameText = ""
            }
        }
    }

    private var header: some View {
        HStack {
            Text("背景素材").font(.headline)
            Section(header: Text("本機素材佔用空間")) {
                HStack {
                    Text(backgroundManager.storageUsageString)
                        .foregroundColor(backgroundManager.storageUsageString.contains("GB") ? .red : .gray)
                }
            }
            Spacer()
            Button {
                showingNewBackgroundFolderAlert = true
            } label: {
                Image(systemName: "folder.badge.plus").font(.title2)
            }
            PhotosPicker(selection: $selectedPhotosItems, matching: .any(of: [.videos, .images])) {
                Image(systemName: "photo.badge.plus").font(.title2)
            }
        }
        .padding([.horizontal, .top])
    }

    private var backgroundFolderStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                if backgroundManager.backgroundFolders.isEmpty {
                    Button {
                        showingNewBackgroundFolderAlert = true
                    } label: {
                        Label("建立第一個資料夾", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    ForEach(backgroundManager.backgroundFolders) { folder in
                        Button {
                            backgroundManager.selectBackgroundFolder(folder)
                        } label: {
                            Label(folder.name, systemImage: "folder.fill")
                                .lineLimit(1)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(folder.id == backgroundManager.activeBackgroundFolder?.id ? .blue : .gray)
                        .contextMenu {
                            Button {
                                renamingBackgroundFolder = folder
                                backgroundFolderRenameText = folder.name
                            } label: {
                                Label("重新命名資料夾", systemImage: "pencil")
                            }

                            Button(role: .destructive) {
                                backgroundManager.deleteBackgroundFolder(folder)
                            } label: {
                                Label("刪除資料夾", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    private var backgroundGrid: some View {
        ScrollView(.vertical, showsIndicators: true) {
            let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
            LazyVGrid(columns: columns, spacing: 15) {
                Button {
                    withAnimation { backgroundManager.selectedBackground = nil }
                } label: {
                    VStack(spacing: 6) {
                        Rectangle().fill(Color.black).frame(height: 80).cornerRadius(8)
                        Text("純黑 (無背景)").font(.system(size: 15))
                    }.foregroundColor(.primary)
                }
                .overlay(RoundedRectangle(cornerRadius: 8)
                    .stroke(backgroundManager.selectedBackground == nil ? Color.orange : Color.clear, lineWidth: 3))

                if let folder = backgroundManager.backgroundFolders.first(where: { $0.id == backgroundManager.activeBackgroundFolderID }) {
                    ForEach(folder.backgrounds) { background in
                        Button {
                            withAnimation(.easeInOut(duration: 1.0)) {
                                backgroundManager.selectedBackground = background
                            }
                        } label: {
                            VStack(spacing: 6) {
                                previewImage(for: background)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 80)
                                Text(background.displayName).font(.system(size: 15)).lineLimit(1)
                            }
                        }
                        .contextMenu {
                            Button {
                                renamingBackground = background
                                backgroundRenameText = background.displayName
                            } label: {
                                Label("重新命名", systemImage: "pencil")
                            }

                            Button(role: .destructive) {
                                backgroundManager.deleteBackground(background, from: folder.id)
                            } label: {
                                Label("刪除背景", systemImage: "trash")
                            }
                        }
                    }
                } else {
                    Text("請先選擇或建立背景資料夾")
                        .foregroundColor(.gray)
                        .padding()
                }
            }
            .padding(.horizontal)
        }
    }

    @ViewBuilder
    private func previewImage(for background: BackgroundItem) -> some View {
        ZStack {
            if background.isVideo {
                if let thumbnail = videoThumbnail(for: background.fileURL) {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .overlay(alignment: .center) {
                            Image(systemName: "play.circle.fill")
                                .font(.title)
                                .foregroundColor(.white.opacity(0.85))
                        }
                } else {
                    Rectangle().fill(Color.black)
                        .overlay(Image(systemName: "video.fill").foregroundColor(.white.opacity(0.5)))
                }
            } else if let uiImage = UIImage(contentsOfFile: background.fileURL.path) {
                Image(uiImage: uiImage).resizable().aspectRatio(contentMode: .fill)
            } else {
                Rectangle().fill(Color.gray.opacity(0.3))
            }
        }
        .frame(width: 100, height: 60)
        .cornerRadius(8)
        .clipped()
        .overlay(RoundedRectangle(cornerRadius: 8)
            .stroke(backgroundManager.selectedBackground?.id == background.id ? Color.orange : Color.clear, lineWidth: 3))
    }

    private func videoThumbnail(for url: URL) -> UIImage? {
        if let cached = Self.thumbnailCache.object(forKey: url as NSURL) {
            return cached
        }

        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        guard let cgImage = try? generator.copyCGImage(at: .zero, actualTime: nil) else { return nil }
        let image = UIImage(cgImage: cgImage)
        Self.thumbnailCache.setObject(image, forKey: url as NSURL)
        return image
    }
}
