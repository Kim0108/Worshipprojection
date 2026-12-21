import SwiftUI

struct SongFolderManagerView: View {
    @ObservedObject var store: SongLibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var folderName = ""
    @State private var editingID: UUID?
    @State private var deletingID: UUID?
    @State private var showingNameAlert = false
    @State private var showingDeleteConfirmation = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.folders) { folder in
                    HStack {
                        Label(folder.name, systemImage: "folder")
                        Spacer()
                        Text("\(folder.songIDs.count) 首").foregroundStyle(.secondary)
                        Menu {
                            Button("重新命名") {
                                editingID = folder.id
                                folderName = folder.name
                                showingNameAlert = true
                            }
                            Button("刪除資料夾", role: .destructive) {
                                deletingID = folder.id
                                showingDeleteConfirmation = true
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }
            .navigationTitle("歌曲資料夾")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("新增資料夾", systemImage: "plus") {
                        editingID = nil
                        folderName = ""
                        showingNameAlert = true
                    }
                }
            }
            .alert(editingID == nil ? "新增資料夾" : "重新命名", isPresented: $showingNameAlert) {
                TextField("資料夾名稱", text: $folderName)
                Button("儲存") {
                    if let editingID { store.renameFolder(editingID, to: folderName) }
                    else { store.createFolder(named: folderName) }
                }
                .disabled(folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("取消", role: .cancel) {}
            }
            .confirmationDialog("刪除資料夾？", isPresented: $showingDeleteConfirmation, titleVisibility: .visible) {
                Button("刪除資料夾", role: .destructive) {
                    if let deletingID { store.deleteFolder(deletingID) }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("歌曲會保留並移至未分類。")
            }
        }
    }
}
