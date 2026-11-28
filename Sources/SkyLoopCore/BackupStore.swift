import Foundation

/// 管理 SkyLoop 自訂替換紀錄與官方原始影片備份（預設存於 ~/Library/Application Support/SkyLoop）
public final class BackupStore: @unchecked Sendable {
    public let baseDirectory: URL
    public let backupsDirectory: URL
    public let manifestURL: URL

    public init(baseDirectory: URL? = nil) {
        let root: URL
        if let custom = baseDirectory {
            root = custom
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            root = appSupport.appendingPathComponent("SkyLoop", isDirectory: true)
        }
        self.baseDirectory = root
        self.backupsDirectory = root.appendingPathComponent("backups", isDirectory: true)
        self.manifestURL = root.appendingPathComponent("manifest.json")
    }

    public func ensureDirectories() throws {
        try FileManager.default.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)
    }

    public func loadRecords() -> [String: CustomSlotRecord] {
        guard let data = try? Data(contentsOf: manifestURL) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([String: CustomSlotRecord].self, from: data)) ?? [:]
    }

    public func saveRecords(_ records: [String: CustomSlotRecord]) throws {
        try ensureDirectories()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(records)
        try data.write(to: manifestURL, options: .atomic)
    }

    public func backupURL(for slotID: String) -> URL {
        // 防禦性取 lastPathComponent，避免即使外部直接呼叫時發生路徑穿越
        let safeID = URL(fileURLWithPath: slotID).lastPathComponent
        return backupsDirectory.appendingPathComponent("\(safeID).mov")
    }

    public func hasBackup(for slotID: String) -> Bool {
        FileManager.default.fileExists(atPath: backupURL(for: slotID).path)
    }

    /// 僅在該位置尚未被 SkyLoop 替換且目前存在原始影片時建立備份（保留真正的官方原檔）
    @discardableResult
    public func backupOriginalIfNeeded(slotID: String, currentVideoURL: URL) throws -> Bool {
        let fm = FileManager.default
        if hasBackup(for: slotID) {
            return true
        }
        let existingRecords = loadRecords()
        if existingRecords[slotID] != nil {
            return false
        }
        guard fm.fileExists(atPath: currentVideoURL.path) else {
            return false
        }
        try ensureDirectories()
        let dst = backupURL(for: slotID)
        try fm.copyItem(at: currentVideoURL, to: dst)
        return true
    }

    public func recordCustomSlot(_ record: CustomSlotRecord) throws {
        var records = loadRecords()
        records[record.slotID] = record
        try saveRecords(records)
    }

    public func removeRecord(for slotID: String, deleteBackup: Bool = false) throws {
        var records = loadRecords()
        records.removeValue(forKey: slotID)
        try saveRecords(records)
        if deleteBackup {
            let bURL = backupURL(for: slotID)
            if FileManager.default.fileExists(atPath: bURL.path) {
                try? FileManager.default.removeItem(at: bURL)
            }
        }
    }
}
