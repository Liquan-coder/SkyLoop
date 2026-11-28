import Darwin
import Foundation

public struct SlotInstallTarget: Sendable {
    public let videosDirectory: URL
    public let requiresPrivilegeFallback: Bool
    public let isModernMacOS: Bool

    public init(videosDirectory: URL, requiresPrivilegeFallback: Bool, isModernMacOS: Bool) {
        self.videosDirectory = videosDirectory
        self.requiresPrivilegeFallback = requiresPrivilegeFallback
        self.isModernMacOS = isModernMacOS
    }
}

public final class SlotManager: @unchecked Sendable {
    public let backupStore: BackupStore
    public let target: SlotInstallTarget

    public static func defaultInstallTarget() -> SlotInstallTarget {
        let fm = FileManager.default
        let modernDir = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.wallpaper/aerials/videos", isDirectory: true)
        let modernParent = modernDir.deletingLastPathComponent()

        // macOS 26 / 27：使用者目錄下的 com.apple.wallpaper/aerials/videos
        if fm.fileExists(atPath: modernDir.path) || fm.fileExists(atPath: modernParent.path) {
            return SlotInstallTarget(
                videosDirectory: modernDir,
                requiresPrivilegeFallback: false,
                isModernMacOS: true
            )
        }

        // macOS 14 Sonoma / 15 Sequoia：系統層級 idleassetsd 目錄
        let legacyDir = URL(
            fileURLWithPath: "/Library/Application Support/com.apple.idleassetsd/Customer/4KSDR240FPS",
            isDirectory: true
        )
        return SlotInstallTarget(
            videosDirectory: legacyDir,
            requiresPrivilegeFallback: !fm.isWritableFile(atPath: legacyDir.path),
            isModernMacOS: false
        )
    }

    public static func defaultVideosDirectory() -> URL {
        defaultInstallTarget().videosDirectory
    }

    public init(backupStore: BackupStore = BackupStore(), target: SlotInstallTarget? = nil) {
        self.backupStore = backupStore
        self.target = target ?? Self.defaultInstallTarget()
    }

    /// 嚴格驗證 slotID 必須為標準 UUID 格式（防止 ../ 路徑穿越攻擊）
    @discardableResult
    public static func validateSlotID(_ slotID: String) throws -> String {
        let trimmed = slotID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed == slotID,
              !trimmed.contains("/"),
              !trimmed.contains("\\"),
              !trimmed.contains(".."),
              let parsed = UUID(uuidString: trimmed),
              parsed.uuidString.caseInsensitiveCompare(trimmed) == .orderedSame else {
            throw SkyLoopError.invalidSlotID(slotID)
        }
        return parsed.uuidString
    }

    public func videoURL(for slotID: String) -> URL {
        target.videosDirectory.appendingPathComponent("\(slotID).mov")
    }

    /// 驗證 slotID 並確認最終路徑嚴格位於目標影片目錄內
    public func validatedVideoURL(for slotID: String) throws -> URL {
        let canonicalID = try Self.validateSlotID(slotID)
        let candidate = target.videosDirectory.appendingPathComponent("\(canonicalID).mov").standardizedFileURL
        let expectedParent = target.videosDirectory.standardizedFileURL
        guard candidate.deletingLastPathComponent() == expectedParent else {
            throw SkyLoopError.invalidSlotID(slotID)
        }
        return candidate
    }

    /// 完整流程：驗證 slotID -> 原生編碼 -> 驗證 tscl/tsas/csgm -> 備份原檔 -> 寫入並補上 SourceURL 防覆蓋 -> 重啟桌布服務
    public func convertAndInstall(
        sourceURL: URL,
        into slotID: String,
        remoteSourceURL: String? = nil,
        options: EncodeOptions = EncodeOptions(),
        restartServices: Bool = true,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> EncodeResult {
        let canonicalID = try Self.validateSlotID(slotID)
        let tempDir = FileManager.default.temporaryDirectory
        let tempOutput = tempDir.appendingPathComponent("skyloop-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: tempOutput) }

        let result = try await AerialEncoder.encode(
            inputURL: sourceURL,
            outputURL: tempOutput,
            options: options,
            onProgress: onProgress
        )

        try installPreparedMOV(
            movURL: tempOutput,
            sourceFileName: sourceURL.lastPathComponent,
            into: canonicalID,
            remoteSourceURL: remoteSourceURL,
            width: result.width,
            height: result.height,
            fps: result.fps,
            fileSize: result.outputSize,
            restartServices: restartServices
        )

        return result
    }

    /// 將已驗證相容的 .mov 安裝到指定空拍位置
    public func installPreparedMOV(
        movURL: URL,
        sourceFileName: String,
        into slotID: String,
        remoteSourceURL: String? = nil,
        width: Int,
        height: Int,
        fps: Double,
        fileSize: Int64,
        restartServices: Bool = true
    ) throws {
        let canonicalID = try Self.validateSlotID(slotID)
        let destination = try validatedVideoURL(for: canonicalID)
        let existingETag = readXattr("LastETag", at: destination)
        let resolvedSourceURL = remoteSourceURL ?? readXattrString("SourceURL", at: destination) ?? AerialCatalog.remoteURL(for: canonicalID)
        let hadBackup = try backupStore.backupOriginalIfNeeded(slotID: canonicalID, currentVideoURL: destination)

        try copyFileEnsuringPermissions(
            from: movURL,
            to: destination,
            sourceURLAttr: resolvedSourceURL,
            lastETagAttr: existingETag
        )

        let record = CustomSlotRecord(
            slotID: canonicalID,
            sourceFileName: sourceFileName,
            installedAt: Date(),
            hadOriginalBackup: hadBackup,
            outputFileSize: fileSize,
            width: width,
            height: height,
            fps: fps
        )
        try backupStore.recordCustomSlot(record)

        if restartServices {
            WallpaperService.restartWallpaperProcesses()
        }
    }

    /// 還原指定位置（有備份則還原原檔，若原本未下載則移除自訂檔讓系統重抓官方版）
    public func restoreSlot(_ slotID: String, restartServices: Bool = true) throws {
        let canonicalID = try Self.validateSlotID(slotID)
        let destination = try validatedVideoURL(for: canonicalID)
        let backup = backupStore.backupURL(for: canonicalID)

        if FileManager.default.fileExists(atPath: backup.path) {
            let backupSourceURL = readXattrString("SourceURL", at: backup) ?? AerialCatalog.remoteURL(for: canonicalID)
            let backupETag = readXattr("LastETag", at: backup)
            try copyFileEnsuringPermissions(
                from: backup,
                to: destination,
                sourceURLAttr: backupSourceURL,
                lastETagAttr: backupETag
            )
            try backupStore.removeRecord(for: canonicalID, deleteBackup: true)
        } else {
            try removeFileIfPresent(at: destination)
            try backupStore.removeRecord(for: canonicalID, deleteBackup: true)
        }

        if restartServices {
            WallpaperService.restartWallpaperProcesses()
        }
    }

    private func copyFileEnsuringPermissions(
        from src: URL,
        to dst: URL,
        sourceURLAttr: String?,
        lastETagAttr: Data?
    ) throws {
        let fm = FileManager.default
        if !target.requiresPrivilegeFallback {
            do {
                try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: dst.path) {
                    try fm.removeItem(at: dst)
                }
                try fm.copyItem(at: src, to: dst)
                try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: dst.path)
                clearQuarantine(at: dst)
                // 寫入官方 SourceURL 延伸屬性並回讀驗證，避免 macOS 誤判 URL 變更而自動重抓覆蓋
                if let urlStr = sourceURLAttr, let data = urlStr.data(using: .utf8) {
                    try writeAndVerifyXattr("SourceURL", data: data, at: dst)
                }
                if let etag = lastETagAttr {
                    try? writeAndVerifyXattr("LastETag", data: etag, at: dst)
                }
                return
            } catch {
                // 若在舊版 macOS 系統目錄權限不足，改用管理員授權
                if !target.isModernMacOS {
                    try privilegedCopy(from: src, to: dst, sourceURLAttr: sourceURLAttr)
                    return
                }
                throw SkyLoopError.fileIOFailed(error.localizedDescription)
            }
        } else {
            try privilegedCopy(from: src, to: dst, sourceURLAttr: sourceURLAttr)
        }
    }

    private func removeFileIfPresent(at url: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        if !target.requiresPrivilegeFallback {
            do {
                try fm.removeItem(at: url)
                return
            } catch {
                if !target.isModernMacOS {
                    try privilegedRemove(at: url)
                    return
                }
                throw SkyLoopError.fileIOFailed(error.localizedDescription)
            }
        } else {
            try privilegedRemove(at: url)
        }
    }

    private func clearQuarantine(at url: URL) {
        _ = removexattr(url.path, "com.apple.quarantine", 0)
    }

    private func readXattr(_ name: String, at url: URL) -> Data? {
        let len = getxattr(url.path, name, nil, 0, 0, 0)
        guard len > 0 else { return nil }
        var data = Data(count: len)
        let readLen = data.withUnsafeMutableBytes { ptr in
            getxattr(url.path, name, ptr.baseAddress, len, 0, 0)
        }
        return readLen == len ? data : nil
    }

    private func readXattrString(_ name: String, at url: URL) -> String? {
        guard let data = readXattr(name, at: url) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func writeAndVerifyXattr(_ name: String, data: Data, at url: URL) throws {
        let rc = data.withUnsafeBytes { ptr in
            setxattr(url.path, name, ptr.baseAddress, data.count, 0, 0)
        }
        guard rc == 0 else {
            let code = errno
            let msg = String(cString: strerror(code))
            throw SkyLoopError.fileIOFailed("無法寫入延伸屬性 \(name)（errno \(code): \(msg)）")
        }
        guard let verified = readXattr(name, at: url), verified == data else {
            throw SkyLoopError.fileIOFailed("寫入延伸屬性 \(name) 後驗證不一致")
        }
    }

    private func shellQuote(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func privilegedCopy(from src: URL, to dst: URL, sourceURLAttr: String?) throws {
        var cmd = "cp -f \(shellQuote(src.path)) \(shellQuote(dst.path)) && chmod 644 \(shellQuote(dst.path)) && (xattr -d com.apple.quarantine \(shellQuote(dst.path)) 2>/dev/null || true)"
        if let urlStr = sourceURLAttr {
            cmd += " && xattr -w SourceURL \(shellQuote(urlStr)) \(shellQuote(dst.path))"
        }
        try runAdminShellScript(cmd)
    }

    private func privilegedRemove(at url: URL) throws {
        let cmd = "rm -f \(shellQuote(url.path))"
        try runAdminShellScript(cmd)
    }

    private func runAdminShellScript(_ shellCommand: String) throws {
        let escaped = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escaped)\" with administrator privileges"

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        let errPipe = Pipe()
        proc.standardError = errPipe
        try proc.run()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Authorization failed"
            throw SkyLoopError.privilegedOperationFailed(errText)
        }
    }
}
