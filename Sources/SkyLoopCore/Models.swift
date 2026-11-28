import Foundation

public enum AerialCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case landscapes = "A33A55D9-EDEA-4596-A850-6C10B54FBBB5"
    case cities = "5EF41171-4862-4F93-800C-AD86CE5E6891"
    case underwater = "8BE8B524-6EAE-43F5-A3E8-01DCFA1BCD4B"
    case space = "55B7C95D-CEAF-4FD8-ADEF-F5BC657D8F6D"

    public var id: String { rawValue }

    public var cliKey: String {
        switch self {
        case .landscapes: return "landscapes"
        case .cities: return "cities"
        case .underwater: return "underwater"
        case .space: return "space"
        }
    }

    public static func fromCLIKey(_ key: String) -> AerialCategory? {
        let lower = key.lowercased()
        return Self.allCases.first { $0.cliKey == lower || $0.rawValue.lowercased() == lower }
    }

    public var localizedKey: String {
        switch self {
        case .landscapes: return "AerialCategoryLandscapes"
        case .cities: return "AerialCategoryCities"
        case .underwater: return "AerialCategoryUnderwater"
        case .space: return "AerialCategorySpace"
        }
    }

    public func defaultName(isChinese: Bool) -> String {
        switch self {
        case .landscapes: return isChinese ? "風景" : "Landscapes"
        case .cities: return isChinese ? "城市風光" : "Cityscape"
        case .underwater: return isChinese ? "水中世界" : "Underwater"
        case .space: return isChinese ? "地球" : "Earth"
        }
    }
}

public struct MOVAtomReport: Equatable, Codable, Sendable {
    public let videoCodec: String?
    public let hasTSCL: Bool
    public let hasTSAS: Bool
    public let hasCSGM: Bool

    public init(videoCodec: String?, hasTSCL: Bool, hasTSAS: Bool, hasCSGM: Bool) {
        self.videoCodec = videoCodec
        self.hasTSCL = hasTSCL
        self.hasTSAS = hasTSAS
        self.hasCSGM = hasCSGM
    }

    /// 系統鎖定畫面原生播放安全檢查：必須是 HEVC (hvc1) 且包含完整時間分層原子
    public var isLockScreenSafe: Bool {
        videoCodec == "hvc1" && hasTSCL && hasTSAS && hasCSGM
    }

    public var missingAtoms: [String] {
        var missing: [String] = []
        if videoCodec != "hvc1" { missing.append("hvc1") }
        if !hasTSCL { missing.append("tscl") }
        if !hasTSAS { missing.append("tsas") }
        if !hasCSGM { missing.append("csgm") }
        return missing
    }
}

public struct VideoMetadata: Equatable, Sendable {
    public let url: URL
    public let width: Int
    public let height: Int
    public let fps: Double
    public let duration: Double
    public let fileSize: Int64
    public let codec: String
    public let atomReport: MOVAtomReport

    public init(
        url: URL,
        width: Int,
        height: Int,
        fps: Double,
        duration: Double,
        fileSize: Int64,
        codec: String,
        atomReport: MOVAtomReport
    ) {
        self.url = url
        self.width = width
        self.height = height
        self.fps = fps
        self.duration = duration
        self.fileSize = fileSize
        self.codec = codec
        self.atomReport = atomReport
    }
}

public struct CustomSlotRecord: Codable, Equatable, Sendable {
    public let slotID: String
    public let sourceFileName: String
    public let installedAt: Date
    public let hadOriginalBackup: Bool
    public let outputFileSize: Int64
    public let width: Int
    public let height: Int
    public let fps: Double

    public init(
        slotID: String,
        sourceFileName: String,
        installedAt: Date,
        hadOriginalBackup: Bool,
        outputFileSize: Int64,
        width: Int,
        height: Int,
        fps: Double
    ) {
        self.slotID = slotID
        self.sourceFileName = sourceFileName
        self.installedAt = installedAt
        self.hadOriginalBackup = hadOriginalBackup
        self.outputFileSize = outputFileSize
        self.width = width
        self.height = height
        self.fps = fps
    }
}

public struct AerialSlot: Identifiable, Equatable, Sendable {
    public let id: String
    public let category: AerialCategory
    public let localizedName: String
    public let englishName: String
    public let preferredOrder: Int
    public let remoteURL: String?
    public let thumbnailURL: URL?
    public let videoURL: URL
    public let isDownloaded: Bool
    public let customRecord: CustomSlotRecord?

    public init(
        id: String,
        category: AerialCategory,
        localizedName: String,
        englishName: String,
        preferredOrder: Int,
        remoteURL: String? = nil,
        thumbnailURL: URL?,
        videoURL: URL,
        isDownloaded: Bool,
        customRecord: CustomSlotRecord?
    ) {
        self.id = id
        self.category = category
        self.localizedName = localizedName
        self.englishName = englishName
        self.preferredOrder = preferredOrder
        self.remoteURL = remoteURL
        self.thumbnailURL = thumbnailURL
        self.videoURL = videoURL
        self.isDownloaded = isDownloaded
        self.customRecord = customRecord
    }

    public var isCustomized: Bool {
        customRecord != nil
    }
}

public enum ResolutionCap: String, CaseIterable, Identifiable, Codable, Sendable {
    case original
    case uhd4K
    case fhd1080p

    public var id: String { rawValue }

    public var maxWidth: Int? {
        switch self {
        case .original: return nil
        case .uhd4K: return 3840
        case .fhd1080p: return 1920
        }
    }
}

public enum FPSCap: String, CaseIterable, Identifiable, Codable, Sendable {
    case original
    case fps60
    case fps30

    public var id: String { rawValue }

    public var maxFPS: Double? {
        switch self {
        case .original: return nil
        case .fps60: return 60.0
        case .fps30: return 30.0
        }
    }
}

public struct EncodeOptions: Equatable, Sendable {
    public var bitrateMbps: Int
    public var resolutionCap: ResolutionCap
    public var fpsCap: FPSCap
    public var maxDurationSeconds: Double?

    public init(
        bitrateMbps: Int = 18,
        resolutionCap: ResolutionCap = .original,
        fpsCap: FPSCap = .original,
        maxDurationSeconds: Double? = nil
    ) {
        self.bitrateMbps = max(4, min(40, bitrateMbps))
        self.resolutionCap = resolutionCap
        self.fpsCap = fpsCap
        self.maxDurationSeconds = maxDurationSeconds
    }
}

public struct EncodeResult: Equatable, Sendable {
    public let outputURL: URL
    public let frameCount: Int
    public let outputSize: Int64
    public let width: Int
    public let height: Int
    public let fps: Double
    public let atomReport: MOVAtomReport

    public init(
        outputURL: URL,
        frameCount: Int,
        outputSize: Int64,
        width: Int,
        height: Int,
        fps: Double,
        atomReport: MOVAtomReport
    ) {
        self.outputURL = outputURL
        self.frameCount = frameCount
        self.outputSize = outputSize
        self.width = width
        self.height = height
        self.fps = fps
        self.atomReport = atomReport
    }
}

public enum SkyLoopError: LocalizedError {
    case noVideoTrack
    case invalidDimensions
    case readerStartFailed(String)
    case writerStartFailed(String)
    case encoderCreateFailed(Int32)
    case encoderPropertyFailed(String, Int32)
    case encodeFrameFailed(Int32)
    case writerFinishFailed(String)
    case verificationFailed(MOVAtomReport)
    case cancelled
    case catalogNotFound
    case slotNotFound(String)
    case invalidSlotID(String)
    case privilegedOperationFailed(String)
    case fileIOFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noVideoTrack:
            return "找不到視訊軌道（No video track found）"
        case .invalidDimensions:
            return "無法讀取影片解析度（Invalid video dimensions）"
        case .readerStartFailed(let msg):
            return "無法開始解碼來源影片：\(msg)"
        case .writerStartFailed(let msg):
            return "無法建立輸出 MOV 檔案：\(msg)"
        case .encoderCreateFailed(let code):
            return "無法建立 VideoToolbox HEVC 編碼器（OSStatus \(code)）"
        case .encoderPropertyFailed(let key, let code):
            return "設定編碼參數 \(key) 失敗（OSStatus \(code)）"
        case .encodeFrameFailed(let code):
            return "編碼影格失敗（OSStatus \(code)）"
        case .writerFinishFailed(let msg):
            return "封裝輸出檔案失敗：\(msg)"
        case .verificationFailed(let report):
            return "轉檔後自我驗證未通過，缺少：\(report.missingAtoms.joined(separator: ", "))"
        case .cancelled:
            return "已取消轉檔（Cancelled）"
        case .catalogNotFound:
            return "找不到 macOS 內建空拍清單（Aerial manifest not found）"
        case .slotNotFound(let id):
            return "找不到空拍位置：\(id)"
        case .invalidSlotID(let id):
            return "無效的空拍位置 ID（必須為標準 UUID 格式）：\(id)"
        case .privilegedOperationFailed(let msg):
            return "管理員權限操作失敗：\(msg)"
        case .fileIOFailed(let msg):
            return "檔案讀寫失敗：\(msg)"
        }
    }
}
