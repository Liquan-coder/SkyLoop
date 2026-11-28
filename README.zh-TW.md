# SkyLoop

原生 macOS 動態桌布與鎖定畫面轉檔工具 — **零背景常駐、免裝 ffmpeg、不需關閉 SIP**。

[English README](./README.md)

## 為什麼需要 SkyLoop？

如果你把一般 `ffmpeg` 轉出來的 `.mov` 直接放進 macOS 空拍桌布資料夾，桌面靜態畫面通常正常，但進入鎖定畫面或解鎖減速時常常會**直接變全黑**。

這是因為 macOS 原生空拍引擎（`WallpaperAerialsExtension`）需要 **HEVC Main 10（`hvc1`，10-bit）** 且具備 **HEVC 時間分層原子（`sgpd 'tscl'`、`sgpd 'tsas'`、`csgm`）** 的 `.mov` 檔案；少了時間分層會在切換狀態時觸發 `WallpaperExtensionKit.VideoSampleReadingErrors Code=4` 而清空畫面。

**SkyLoop** 只呼叫 Apple 公開的 `AVFoundation` 與 `VideoToolbox` 原生框架（啟用 `HEVC Main 10` 與 `BaseLayerFrameRate`），用硬體編碼器轉出完全符合 macOS 原生規格的 `.mov`，並內建視覺化空拍位置管理、自動備份與一鍵還原。

套用完成後**直接關掉 SkyLoop 就好**，平常完全由 macOS 原生播放器硬體解碼，不佔背景記憶體也不耗電。

## 主要功能

- **原生 SwiftUI 介面（`SkyLoop.app`）**：
  - 離線讀取系統內建官方空拍縮圖與多語系名稱（繁體中文／English，自動跟隨系統語言並支援手動切換）。
  - 拖拉匯入 `.mp4` / `.mov` / `.m4v`，內建靜音無縫循環預覽與規格資訊卡。
  - 可自訂碼率、解析度上限、FPS 上限，也可選擇「僅匯出 `.mov`」。
  - 轉檔完成自動檢查 `hvc1` + `tscl` / `tsas` / `csgm`，確保鎖定畫面不黑屏。
  - 自動補寫與系統清單一致的 `SourceURL` 延伸屬性，防止 macOS 26/27 誤判版本變更而在背景重抓官方原檔覆蓋。
  - 替換前自動備份原檔，隨時一鍵還原官方空拍。
  - 自動判斷系統版本：支援 **macOS 26/27**（免 sudo 直接寫入使用者目錄）與 **macOS 14/15**（`idleassetsd` 系統目錄）。
- **命令列工具（`skyloop`）**：
  - `skyloop convert`、`inspect`、`list`、`install`、`restore`、`restart`

## 直接下載安裝

到 [**GitHub Releases**](https://github.com/Liquan-coder/SkyLoop/releases/latest) 下載最新版的 **`SkyLoop-v*.dmg`**：

1. 打開 `.dmg` 映像檔，把 **SkyLoop.app** 拖進 **「應用程式（Applications）」** 資料夾。
2. 因為本開源工具使用本機簽章（未使用付費 Apple Developer ID 公證），第一次開啟若跳出「無法驗證開發者／已損毀」，請在終端機執行一次：
   ```bash
   xattr -cr /Applications/SkyLoop.app
   ```
3. 之後即可直接雙擊開啟使用，套用完成就可以關掉 App！

## 從原始碼建置

只需要安裝 Xcode Command Line Tools（`xcode-select --install`）：

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open dist/SkyLoop.app
```

執行測試：

```bash
swift test
```

## 注意事項與免責聲明

- SkyLoop 為獨立開源工具，與 Apple Inc. 無關。
- 本專案不包含任何受版權保護的影片或圖片素材。
- 「系統設定 → 背景圖片」上的縮圖位於唯讀系統區，替換後縮圖仍會顯示原本官方風景圖，但點選套用後桌面與鎖定畫面皆會播放你自訂的影片。

## 授權

[MIT](./LICENSE)
