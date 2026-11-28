import Foundation

public struct AerialManifestSource: Sendable {
    public let entriesURL: URL
    public let loctableURL: URL?
    public let thumbnailsDir: URL
    public let isModernMacOS: Bool

    public init(entriesURL: URL, loctableURL: URL?, thumbnailsDir: URL, isModernMacOS: Bool) {
        self.entriesURL = entriesURL
        self.loctableURL = loctableURL
        self.thumbnailsDir = thumbnailsDir
        self.isModernMacOS = isModernMacOS
    }
}

public enum AerialCatalog {
    public static let modernResourcesDir = URL(
        fileURLWithPath: "/System/Library/ExtensionKit/Extensions/WallpaperAerialsExtension.appex/Contents/Resources"
    )
    public static let legacyCustomerDir = URL(
        fileURLWithPath: "/Library/Application Support/com.apple.idleassetsd/Customer"
    )

    public static func detectManifestSource() -> AerialManifestSource? {
        let fm = FileManager.default
        let modernEntries = modernResourcesDir.appendingPathComponent("entries.json")
        if fm.fileExists(atPath: modernEntries.path) {
            let loc = modernResourcesDir
                .appendingPathComponent("TVIdleScreenStrings.bundle/Contents/Resources/Localizable.nocache.loctable")
            return AerialManifestSource(
                entriesURL: modernEntries,
                loctableURL: fm.fileExists(atPath: loc.path) ? loc : nil,
                thumbnailsDir: modernResourcesDir,
                isModernMacOS: true
            )
        }

        let legacyEntries = legacyCustomerDir.appendingPathComponent("entries.json")
        if fm.fileExists(atPath: legacyEntries.path) {
            let loc = legacyCustomerDir
                .appendingPathComponent("TVIdleScreenStrings.bundle/Contents/Resources/Localizable.nocache.loctable")
            let snaps = legacyCustomerDir.deletingLastPathComponent().appendingPathComponent("snapshots")
            return AerialManifestSource(
                entriesURL: legacyEntries,
                loctableURL: fm.fileExists(atPath: loc.path) ? loc : nil,
                thumbnailsDir: snaps,
                isModernMacOS: false
            )
        }
        return nil
    }

    public static func loadSlots(
        languageCode: String? = nil,
        videosDirectory: URL? = nil,
        customRecords: [String: CustomSlotRecord] = [:]
    ) throws -> [AerialSlot] {
        guard let source = detectManifestSource() else {
            throw SkyLoopError.catalogNotFound
        }
        let entriesData = try Data(contentsOf: source.entriesURL)
        let loctableData = source.loctableURL.flatMap { try? Data(contentsOf: $0) }
        let targetVideosDir = videosDirectory ?? SlotManager.defaultVideosDirectory()

        return try parseCatalog(
            entriesData: entriesData,
            loctableData: loctableData,
            thumbnailsDir: source.thumbnailsDir,
            videosDirectory: targetVideosDir,
            isModernThumbnails: source.isModernMacOS,
            languageCode: languageCode,
            customRecords: customRecords
        )
    }

    public static func parseCatalog(
        entriesData: Data,
        loctableData: Data?,
        thumbnailsDir: URL,
        videosDirectory: URL,
        isModernThumbnails: Bool = true,
        languageCode: String? = nil,
        customRecords: [String: CustomSlotRecord] = [:]
    ) throws -> [AerialSlot] {
        struct RawManifest: Decodable {
            struct RawAsset: Decodable {
                let id: String
                let categories: [String]?
                let localizedNameKey: String?
                let accessibilityLabel: String?
                let preferredOrder: Int?
                let url4KSDR240FPS: String?

                enum CodingKeys: String, CodingKey {
                    case id
                    case categories
                    case localizedNameKey
                    case accessibilityLabel
                    case preferredOrder
                    case url4KSDR240FPS = "url-4K-SDR-240FPS"
                }
            }
            let assets: [RawAsset]
        }

        let manifest = try JSONDecoder().decode(RawManifest.self, from: entriesData)
        let stringTable = loadLocalizedStrings(loctableData: loctableData, languageCode: languageCode)
        let fm = FileManager.default

        var result: [AerialSlot] = []
        result.reserveCapacity(manifest.assets.count)

        for asset in manifest.assets {
            guard let catID = asset.categories?.first(where: { AerialCategory(rawValue: $0) != nil }),
                  let category = AerialCategory(rawValue: catID) else {
                continue
            }

            let englishName = asset.accessibilityLabel ?? asset.id
            let localizedName: String
            if let key = asset.localizedNameKey, let translated = stringTable[key], !translated.isEmpty {
                localizedName = translated
            } else {
                localizedName = englishName
            }

            let thumbCandidate: URL
            if isModernThumbnails {
                thumbCandidate = thumbnailsDir.appendingPathComponent("\(asset.id).png")
            } else {
                thumbCandidate = thumbnailsDir.appendingPathComponent("asset-preview-\(asset.id).jpg")
            }
            let thumbURL = fm.fileExists(atPath: thumbCandidate.path) ? thumbCandidate : nil

            let videoURL = videosDirectory.appendingPathComponent("\(asset.id).mov")
            let isDownloaded = fm.fileExists(atPath: videoURL.path)

            result.append(AerialSlot(
                id: asset.id,
                category: category,
                localizedName: localizedName,
                englishName: englishName,
                preferredOrder: asset.preferredOrder ?? 9999,
                remoteURL: asset.url4KSDR240FPS,
                thumbnailURL: thumbURL,
                videoURL: videoURL,
                isDownloaded: isDownloaded,
                customRecord: customRecords[asset.id]
            ))
        }

        result.sort { lhs, rhs in
            if lhs.category != rhs.category {
                let order = AerialCategory.allCases
                return (order.firstIndex(of: lhs.category) ?? 0) < (order.firstIndex(of: rhs.category) ?? 0)
            }
            if lhs.preferredOrder != rhs.preferredOrder {
                return lhs.preferredOrder < rhs.preferredOrder
            }
            return lhs.localizedName.localizedCompare(rhs.localizedName) == .orderedAscending
        }

        return result
    }

    /// 查詢指定空拍 UUID 在系統清單裡的官方遠端 URL（寫入 SourceURL xattr 以防 macOS 自動重抓覆蓋）
    public static func remoteURL(for slotID: String) -> String? {
        guard let slots = try? loadSlots() else { return nil }
        return slots.first(where: { $0.id.caseInsensitiveCompare(slotID) == .orderedSame })?.remoteURL
    }

    private static func loadLocalizedStrings(loctableData: Data?, languageCode: String?) -> [String: String] {
        guard let data = loctableData,
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return [:]
        }

        let preferred: [String]
        if let code = languageCode, !code.isEmpty {
            let normalized = code.replacingOccurrences(of: "-", with: "_")
            if normalized.lowercased().hasPrefix("zh_hant") || normalized.lowercased() == "zh_tw" {
                preferred = ["zh_TW", "zh_HK", "en"]
            } else if normalized.lowercased().hasPrefix("zh") {
                preferred = ["zh_CN", "zh_TW", "en"]
            } else {
                preferred = [normalized, "en"]
            }
        } else {
            let sys = Locale.preferredLanguages.first ?? "en"
            if sys.lowercased().hasPrefix("zh-hant") || sys.lowercased().contains("tw") || sys.lowercased().contains("hk") {
                preferred = ["zh_TW", "zh_HK", "en"]
            } else if sys.lowercased().hasPrefix("zh") {
                preferred = ["zh_CN", "zh_TW", "en"]
            } else {
                let short = sys.replacingOccurrences(of: "-", with: "_")
                preferred = [short, String(short.prefix(2)), "en"]
            }
        }

        for key in preferred {
            if let dict = plist[key] as? [String: String] {
                return dict
            }
        }
        return plist["en"] as? [String: String] ?? [:]
    }
}
