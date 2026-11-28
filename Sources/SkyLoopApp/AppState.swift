import AppKit
import Foundation
import SkyLoopCore
import SwiftUI

enum SlotFilterTab: Hashable, Identifiable {
    case category(AerialCategory)
    case custom

    var id: String {
        switch self {
        case .category(let cat): return cat.rawValue
        case .custom: return "custom"
        }
    }
}

struct StatusBanner: Equatable {
    enum Kind {
        case success
        case error
        case info
    }
    let kind: Kind
    let title: String
    let detail: String?
    let revealURL: URL?
    let showOpenSettings: Bool
}

@MainActor
final class AppState: ObservableObject {
    @Published var language: AppLanguage = .auto {
        didSet { reloadCatalog() }
    }
    @Published var selectedTab: SlotFilterTab = .category(.landscapes)
    @Published var searchText: String = ""
    @Published var slots: [AerialSlot] = []
    @Published var selectedSlotID: String?

    @Published var sourceMetadata: VideoMetadata?
    @Published var encodeOptions: EncodeOptions = EncodeOptions()

    @Published var isProcessing: Bool = false
    @Published var progress: Double = 0.0
    @Published var banner: StatusBanner?

    let slotManager: SlotManager
    private var activeTask: Task<Void, Never>?
    private let thumbnailCache = NSCache<NSURL, NSImage>()

    var l10n: L10n { L10n(language: language) }

    init() {
        self.slotManager = SlotManager()
        self.thumbnailCache.countLimit = 240
        reloadCatalog()
    }

    var selectedSlot: AerialSlot? {
        guard let id = selectedSlotID else { return nil }
        return slots.first { $0.id == id }
    }

    var customSlotsCount: Int {
        slots.filter { $0.isCustomized }.count
    }

    var filteredSlots: [AerialSlot] {
        let base: [AerialSlot]
        switch selectedTab {
        case .category(let cat):
            base = slots.filter { $0.category == cat }
        case .custom:
            base = slots.filter { $0.isCustomized }
        }

        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.localizedName.lowercased().contains(q)
                || $0.englishName.lowercased().contains(q)
                || $0.id.lowercased().contains(q)
                || ($0.customRecord?.sourceFileName.lowercased().contains(q) ?? false)
        }
    }

    func thumbnailImage(for url: URL?) -> NSImage? {
        guard let url else { return nil }
        if let cached = thumbnailCache.object(forKey: url as NSURL) {
            return cached
        }
        guard let img = NSImage(contentsOf: url) else { return nil }
        thumbnailCache.setObject(img, forKey: url as NSURL)
        return img
    }

    func reloadCatalog() {
        do {
            let records = slotManager.backupStore.loadRecords()
            let loaded = try AerialCatalog.loadSlots(
                languageCode: language.catalogLanguageCode,
                videosDirectory: slotManager.target.videosDirectory,
                customRecords: records
            )
            self.slots = loaded
            if selectedSlotID == nil || !loaded.contains(where: { $0.id == selectedSlotID }) {
                selectedSlotID = loaded.first(where: { $0.category == .landscapes })?.id ?? loaded.first?.id
            }
        } catch {
            banner = StatusBanner(
                kind: .error,
                title: error.localizedDescription,
                detail: nil,
                revealURL: nil,
                showOpenSettings: false
            )
        }
    }

    func loadSourceVideo(url: URL) {
        banner = nil
        Task {
            do {
                let meta = try await VideoProbe.probe(url: url)
                self.sourceMetadata = meta
                // 依解析度自動建議合適的預設碼率
                if meta.width <= 1920 {
                    self.encodeOptions.bitrateMbps = 12
                } else {
                    self.encodeOptions.bitrateMbps = 18
                }
            } catch {
                self.banner = StatusBanner(
                    kind: .error,
                    title: error.localizedDescription,
                    detail: nil,
                    revealURL: nil,
                    showOpenSettings: false
                )
            }
        }
    }

    func pickSourceVideoPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie, .movie]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            loadSourceVideo(url: url)
        }
    }

    func applyToSelectedSlot() {
        guard let source = sourceMetadata, let slot = selectedSlot, !isProcessing else { return }
        isProcessing = true
        progress = 0
        banner = nil
        let options = encodeOptions
        let manager = slotManager

        activeTask = Task {
            do {
                let result = try await manager.convertAndInstall(
                    sourceURL: source.url,
                    into: slot.id,
                    remoteSourceURL: slot.remoteURL,
                    options: options,
                    restartServices: true
                ) { [weak self] p in
                    Task { @MainActor [weak self] in
                        self?.progress = p
                    }
                }
                self.activeTask = nil
                self.isProcessing = false
                self.progress = 1.0
                self.reloadCatalog()
                let sizeText = ByteCountFormatter.string(fromByteCount: result.outputSize, countStyle: .file)
                self.banner = StatusBanner(
                    kind: .success,
                    title: l10n.successAppliedTitle,
                    detail: "\(slot.localizedName) · \(result.width)×\(result.height) @ \(Int(result.fps.rounded()))fps · \(sizeText) · HEVC Main 10 (tscl/tsas/csgm ✓)\n\(l10n.successAppliedHint)",
                    revealURL: nil,
                    showOpenSettings: true
                )
            } catch {
                self.isProcessing = false
                if case SkyLoopError.cancelled = error {
                    self.banner = nil
                } else {
                    self.banner = StatusBanner(
                        kind: .error,
                        title: error.localizedDescription,
                        detail: nil,
                        revealURL: nil,
                        showOpenSettings: false
                    )
                }
            }
        }
    }

    func exportOnlyPanel() {
        guard let source = sourceMetadata, !isProcessing else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.quickTimeMovie]
        let baseName = source.url.deletingPathExtension().lastPathComponent
        panel.nameFieldStringValue = "\(baseName)-skyloop.mov"
        guard panel.runModal() == .OK, let outputURL = panel.url else { return }

        isProcessing = true
        progress = 0
        banner = nil
        let options = encodeOptions

        activeTask = Task {
            do {
                let result = try await AerialEncoder.encode(
                    inputURL: source.url,
                    outputURL: outputURL,
                    options: options
                ) { [weak self] p in
                    Task { @MainActor [weak self] in
                        self?.progress = p
                    }
                }
                self.activeTask = nil
                self.isProcessing = false
                self.progress = 1.0
                let sizeText = ByteCountFormatter.string(fromByteCount: result.outputSize, countStyle: .file)
                self.banner = StatusBanner(
                    kind: .success,
                    title: l10n.successExportTitle,
                    detail: "\(outputURL.lastPathComponent) · \(result.width)×\(result.height) @ \(Int(result.fps.rounded()))fps · \(sizeText) · tscl/tsas/csgm ✓",
                    revealURL: outputURL,
                    showOpenSettings: false
                )
            } catch {
                self.isProcessing = false
                if case SkyLoopError.cancelled = error {
                    self.banner = nil
                } else {
                    self.banner = StatusBanner(
                        kind: .error,
                        title: error.localizedDescription,
                        detail: nil,
                        revealURL: nil,
                        showOpenSettings: false
                    )
                }
            }
        }
    }

    func cancelEncoding() {
        activeTask?.cancel()
        activeTask = nil
    }

    func restoreSelectedSlot() {
        guard let slot = selectedSlot, !isProcessing else { return }
        do {
            try slotManager.restoreSlot(slot.id, restartServices: true)
            reloadCatalog()
            banner = StatusBanner(
                kind: .info,
                title: l10n.restoredBanner,
                detail: slot.localizedName,
                revealURL: nil,
                showOpenSettings: true
            )
        } catch {
            banner = StatusBanner(
                kind: .error,
                title: error.localizedDescription,
                detail: nil,
                revealURL: nil,
                showOpenSettings: false
            )
        }
    }

    func restartWallpaperServices() {
        WallpaperService.restartWallpaperProcesses()
        banner = StatusBanner(
            kind: .info,
            title: l10n.restartedBanner,
            detail: nil,
            revealURL: nil,
            showOpenSettings: false
        )
    }
}
