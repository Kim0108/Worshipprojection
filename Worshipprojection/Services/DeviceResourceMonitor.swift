import Foundation
internal import Combine
import Darwin

/// Tracks app Documents usage and resident memory, and only cleans this app's own import temp files.
final class DeviceResourceMonitor: ObservableObject {
    @Published private(set) var storageUsageString = "計算中..."
    @Published private(set) var memoryUsageString = "計算中..."
    private var timer: AnyCancellable?
    private let documents: URL

    init(documents: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]) {
        self.documents = documents
    }

    func startMonitoring() {
        guard timer == nil else { return }
        timer = Timer.publish(every: 2.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.updateMemoryUsage() }
    }

    func updateStorageUsage() {
        do {
            let urls = try FileManager.default.contentsOfDirectory(at: documents, includingPropertiesForKeys: [.fileSizeKey])
            let total = try urls.reduce(Int64(0)) { sum, url in
                let value = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                return sum + Int64(value)
            }
            let formatter = ByteCountFormatter()
            formatter.allowedUnits = [.useMB, .useGB]
            formatter.countStyle = .file
            storageUsageString = formatter.string(fromByteCount: total)
        } catch {
            print("❌ 計算硬碟空間失敗: \(error)")
        }
    }

    func updateMemoryUsage() {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            memoryUsageString = String(format: "%.1f MB", Double(info.resident_size) / 1024 / 1024)
        }
    }

    func clearImportTemporaryFiles() {
        let directory = FileManager.default.temporaryDirectory
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for file in files where file.lastPathComponent.hasPrefix("worshipprojection-transfer-") {
            try? FileManager.default.removeItem(at: file)
        }
    }

    func refreshAfterCleanup(backgroundIsActive: Bool) {
        clearImportTemporaryFiles()
        if !backgroundIsActive { URLCache.shared.removeAllCachedResponses() }
        updateStorageUsage()
        updateMemoryUsage()
    }
}
