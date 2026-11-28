import AppKit
import Foundation

public enum WallpaperService {
    /// 重啟 macOS 桌布與空拍影片背景服務，讓新替換的 .mov 立即生效
    public static func restartWallpaperProcesses() {
        let targets = ["WallpaperAerialsExtension", "WallpaperVideoExtension", "WallpaperAgent"]
        for name in targets {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            proc.arguments = [name]
            proc.standardOutput = Pipe()
            proc.standardError = Pipe()
            try? proc.run()
            proc.waitUntilExit()
        }
    }

    /// 開啟「系統設定 → 背景圖片」頁面
    public static func openWallpaperSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.desktopscreeneffect"
        ]
        for str in urls {
            if let url = URL(string: str), NSWorkspace.shared.open(url) {
                return
            }
        }
    }
}
