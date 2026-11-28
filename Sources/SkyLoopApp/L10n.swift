import Foundation
import SkyLoopCore

public enum AppLanguage: String, CaseIterable, Identifiable {
    case auto
    case zhHant
    case en

    public var id: String { rawValue }

    public var resolvedIsChinese: Bool {
        switch self {
        case .zhHant: return true
        case .en: return false
        case .auto:
            let primary = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return primary.hasPrefix("zh")
        }
    }

    public var catalogLanguageCode: String? {
        switch self {
        case .auto: return nil
        case .zhHant: return "zh_TW"
        case .en: return "en"
        }
    }

    public var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .zhHant: return "繁體中文"
        case .en: return "English"
        }
    }
}

/// 中英雙語字串表，自動跟隨系統語言並支援工具列即時切換
struct L10n {
    let zh: Bool

    init(language: AppLanguage) {
        self.zh = language.resolvedIsChinese
    }

    var appSubtitle: String { zh ? "原生 macOS 動態桌布與鎖定畫面工具" : "Native macOS Live Wallpaper & Lock Screen Tool" }
    var searchPlaceholder: String { zh ? "搜尋空拍名稱或 UUID…" : "Search aerial name or UUID…" }
    var customFilter: String { zh ? "已自訂" : "Custom" }
    var allSlotsHeader: String { zh ? "系統空拍位置" : "System Aerial Slots" }
    var slotCountSuffix: String { zh ? "個位置" : "slots" }
    var badgeCustom: String { zh ? "已自訂" : "Custom" }
    var badgeDownloaded: String { zh ? "已下載" : "Local" }
    var badgeCloud: String { zh ? "未下載" : "Cloud" }

    var toolbarRestart: String { zh ? "重啟桌布服務" : "Restart Wallpaper" }
    var toolbarOpenSettings: String { zh ? "開啟背景圖片設定" : "Wallpaper Settings" }
    var toolbarRefresh: String { zh ? "重新整理" : "Refresh" }

    var selectSlotPromptTitle: String { zh ? "從左側選取一個系統空拍位置" : "Select an Aerial Slot" }
    var selectSlotPromptBody: String {
        zh
            ? "選取要替換的官方空拍位置，或直接拖入影片使用「僅匯出 .mov」功能。"
            : "Pick an official aerial slot to replace, or drop a video to export a lock-screen-safe .mov."
    }

    var selectedSlotSection: String { zh ? "目標空拍位置" : "Target Aerial Slot" }
    var restoreOfficial: String { zh ? "還原官方原版" : "Restore Official" }
    var copyUUID: String { zh ? "複製 UUID" : "Copy UUID" }
    var copied: String { zh ? "已複製" : "Copied" }
    var customReplacedWith: String { zh ? "目前套用" : "Current File" }
    var hasBackupTag: String { zh ? "已備份原檔" : "Backup Saved" }
    var noBackupTag: String { zh ? "還原時將恢復雲端官方版" : "Restore reverts to cloud official" }

    var importVideoSection: String { zh ? "匯入影片" : "Import Video" }
    var dropHintTitle: String { zh ? "將 .mp4 / .mov 影片拖曳到這裡" : "Drop .mp4 / .mov video here" }
    var dropHintSubtitle: String { zh ? "建議 16:9 橫向、1080p 或 4K 循環影片" : "Recommended: 16:9 landscape, 1080p or 4K loop" }
    var chooseFile: String { zh ? "選擇影片…" : "Choose Video…" }
    var changeFile: String { zh ? "更換影片" : "Change" }

    var statResolution: String { zh ? "解析度" : "Resolution" }
    var statFPS: String { zh ? "幀率" : "Frame Rate" }
    var statDuration: String { zh ? "長度" : "Duration" }
    var statSize: String { zh ? "大小" : "Size" }

    var alreadyCompatibleNote: String {
        zh ? "此影片已具備 HEVC + 時間分層（tscl/tsas/csgm）" : "Already has HEVC + temporal layers (tscl/tsas/csgm)"
    }
    var needsConvertNote: String {
        zh ? "將自動轉成 HEVC Main 10 + 時間分層（鎖定畫面不黑屏）" : "Will convert to HEVC Main 10 + temporal layers (lock-screen safe)"
    }

    var encodeSettingsSection: String { zh ? "轉檔設定" : "Encoding Settings" }
    var bitrateLabel: String { zh ? "目標碼率" : "Bitrate" }
    var resolutionCapLabel: String { zh ? "解析度上限" : "Max Resolution" }
    var fpsCapLabel: String { zh ? "幀率上限" : "Max FPS" }
    var capOriginal: String { zh ? "保持原樣" : "Original" }

    var applyToSlotButton: String { zh ? "轉檔並套用到此位置" : "Convert & Apply to Slot" }
    var exportOnlyButton: String { zh ? "僅匯出 .mov…" : "Export .mov Only…" }
    var cancelButton: String { zh ? "取消" : "Cancel" }
    var encodingStatus: String { zh ? "正在用 Apple 硬體編碼器轉檔…" : "Hardware encoding with VideoToolbox…" }

    var successAppliedTitle: String { zh ? "已套用並重啟桌布服務" : "Applied & Restarted Wallpaper" }
    var successAppliedHint: String {
        zh
            ? "請在「系統設定 → 背景圖片」點選此空拍位置（縮圖仍顯示原本風景圖，套用後即為你的影片）。"
            : "Select this slot in System Settings → Wallpaper (thumbnail stays Apple's preview, playback uses your video)."
    }
    var successExportTitle: String { zh ? "已匯出鎖定畫面相容 .mov" : "Exported Lock-Screen-Safe .mov" }
    var revealInFinder: String { zh ? "在 Finder 顯示" : "Show in Finder" }
    var restoredBanner: String { zh ? "已還原為官方空拍並重啟桌布服務" : "Restored to official aerial & restarted wallpaper" }
    var restartedBanner: String { zh ? "已重啟系統桌布服務" : "Restarted WallpaperAgent & WallpaperAerialsExtension" }

    var emptyCustomList: String { zh ? "目前還沒有透過 SkyLoop 替換的空拍位置" : "No custom slots replaced by SkyLoop yet" }
    var emptySearchList: String { zh ? "找不到符合的空拍位置" : "No matching aerial slots" }

    func categoryName(_ category: AerialCategory) -> String {
        category.defaultName(isChinese: zh)
    }

    func resolutionCapName(_ cap: ResolutionCap) -> String {
        switch cap {
        case .original: return capOriginal
        case .uhd4K: return "4K (3840)"
        case .fhd1080p: return "1080p (1920)"
        }
    }

    func fpsCapName(_ cap: FPSCap) -> String {
        switch cap {
        case .original: return capOriginal
        case .fps60: return "60 fps"
        case .fps30: return "30 fps"
        }
    }
}
