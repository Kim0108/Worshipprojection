import SwiftUI
import UIKit

struct ProjectFileManagementView: View {
    @ObservedObject var manager: LyricManager
    @ObservedObject var backgroundManager: BackgroundManager
    @Binding var exportFormat: ProjectExportFormat
    var onExport: () -> Void
    var onImport: () -> Void
    var onMessage: (String) -> Void

    var body: some View {
        List {
            Section("可攜式專案包") {
                Picker("匯出格式", selection: $exportFormat) {
                    ForEach(ProjectExportFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }

                Button {
                    onExport()
                } label: {
                    Label("匯出歌曲、流程與格式", systemImage: "square.and.arrow.up")
                }

                Button {
                    onImport()
                } label: {
                    Label("匯入專案包", systemImage: "square.and.arrow.down")
                }
            }

            Section("Web 提詞機") {
                if manager.webServer.isRunning {
                    LabeledContent("網址", value: manager.webServer.urlString ?? "取得中")
                    if let urlString = manager.webServer.urlString {
                        Button {
                            UIPasteboard.general.string = urlString
                            onMessage("已複製 Web 提詞機網址：\(urlString)")
                        } label: {
                            Label("複製網址", systemImage: "doc.on.doc")
                        }
                    }
                    Button {
                        manager.stopWebTeleprompter()
                    } label: {
                        Label("停止 Web 提詞機", systemImage: "stop.circle")
                    }
                } else {
                    Text("iPad 開啟後，同一路由器內的手機或電腦可用瀏覽器開啟網址觀看歌詞。")
                        .foregroundColor(.secondary)
                    Button {
                        manager.startWebTeleprompter()
                    } label: {
                        Label("啟動 Web 提詞機", systemImage: "network")
                    }
                }
            }

            Section("目前內容") {
                LabeledContent("歌曲", value: "\(manager.allSongs.count) 首")
                LabeledContent("今日流程", value: "\(manager.todaySetlistEntries.count) 首")
                LabeledContent("背景素材", value: "\(backgroundManager.totalBackgroundCount) 個（不打包）")
                LabeledContent("投放模式", value: manager.projectionMode.title)
            }

            Section("移除所有背景檔") {
                Button(role: .destructive) {
                    backgroundManager.deleteAllBackgrounds()
                } label: {
                    Label("刪除全部背景素材", systemImage: "trash")
                }
            }
            // 💡 新增：App 狀態與內存儀表板
            Section(header: Text("App 資源監測")) {
                HStack {
                    Label("目前執行記憶體", systemImage: "cpu")
                    Spacer()
                    Text(backgroundManager.memoryUsageString)
                        .fontWeight(.bold)
                        .foregroundColor(.blue)
                }
                HStack {
                    Label("背景素材使用空間", systemImage: "internaldrive")
                    Spacer()
                    Text(backgroundManager.storageUsageString)
                        .foregroundColor(.gray)
                }
            }
        }
    }
}
