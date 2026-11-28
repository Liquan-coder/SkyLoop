import Foundation
import Testing
@testable import SkyLoopCore

@Suite("SkyLoopCore Tests")
struct SkyLoopCoreTests {
    // MARK: - Helpers to synthesize valid ISO-BMFF / QuickTime boxes

    private func makeBox(_ type: String, payload: Data) -> Data {
        var data = Data()
        var size = UInt32(8 + payload.count).bigEndian
        data.append(Data(bytes: &size, count: 4))
        data.append(type.data(using: .isoLatin1)!)
        data.append(payload)
        return data
    }

    private func makeSTSD(codec: String) -> Data {
        var payload = Data(count: 8)
        var entrySize = UInt32(16).bigEndian
        payload.append(Data(bytes: &entrySize, count: 4))
        payload.append(codec.data(using: .isoLatin1)!)
        payload.append(Data(count: 8))
        return makeBox("stsd", payload: payload)
    }

    private func makeSGPD(grouping: String) -> Data {
        var payload = Data(count: 4)
        payload.append(grouping.data(using: .isoLatin1)!)
        payload.append(Data(count: 8))
        return makeBox("sgpd", payload: payload)
    }

    private func wrapInMOV(stblChildren: [Data], includeMdat: Bool = true) -> Data {
        var stblPayload = Data()
        for child in stblChildren { stblPayload.append(child) }
        let stbl = makeBox("stbl", payload: stblPayload)
        let minf = makeBox("minf", payload: stbl)
        let mdia = makeBox("mdia", payload: minf)
        let trak = makeBox("trak", payload: mdia)
        let moov = makeBox("moov", payload: trak)

        var file = makeBox("ftyp", payload: "qt  \0\0\0\0qt  ".data(using: .isoLatin1)!)
        if includeMdat {
            file.append(makeBox("mdat", payload: Data(repeating: 0xAA, count: 4096)))
        }
        file.append(moov)
        return file
    }

    // MARK: - MOVAtomInspector Tests

    @Test("Valid HEVC MOV with tscl/tsas/csgm passes lock-screen check")
    func inspectValidTemporalLayerMOV() throws {
        let mov = wrapInMOV(stblChildren: [
            makeSTSD(codec: "hvc1"),
            makeSGPD(grouping: "tscl"),
            makeSGPD(grouping: "tsas"),
            makeBox("csgm", payload: Data(count: 16))
        ])

        let report = MOVAtomInspector.inspect(data: mov)
        #expect(report.videoCodec == "hvc1")
        #expect(report.hasTSCL)
        #expect(report.hasTSAS)
        #expect(report.hasCSGM)
        #expect(report.isLockScreenSafe)
        #expect(report.missingAtoms.isEmpty)

        // 驗證 FileHandle 串流版本
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("test-valid-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try mov.write(to: tmp)
        let fileReport = try MOVAtomInspector.inspect(url: tmp)
        #expect(fileReport == report)
    }

    @Test("Standard ffmpeg MOV missing temporal layers fails check")
    func inspectStandardFFmpegMOVFailsTemporalCheck() {
        let mov = wrapInMOV(stblChildren: [
            makeSTSD(codec: "hvc1"),
            makeSGPD(grouping: "sync")
        ])

        let report = MOVAtomInspector.inspect(data: mov)
        #expect(report.videoCodec == "hvc1")
        #expect(!report.hasTSCL)
        #expect(!report.hasTSAS)
        #expect(!report.hasCSGM)
        #expect(!report.isLockScreenSafe)
        #expect(report.missingAtoms == ["tscl", "tsas", "csgm"])
    }

    @Test("H.264 MOV fails codec check")
    func inspectH264MOVFailsCodecCheck() {
        let mov = wrapInMOV(stblChildren: [
            makeSTSD(codec: "avc1"),
            makeSGPD(grouping: "tscl"),
            makeSGPD(grouping: "tsas"),
            makeBox("csgm", payload: Data(count: 8))
        ])

        let report = MOVAtomInspector.inspect(data: mov)
        #expect(report.videoCodec == "avc1")
        #expect(!report.isLockScreenSafe)
        #expect(report.missingAtoms == ["hvc1"])
    }

    // MARK: - AerialEncoder Sizing Tests

    @Test("Target resolution preserves aspect ratio and even pixel dimensions")
    func computeTargetSizePreservesAspectAndEvenDimensions() {
        let (w1, h1) = AerialEncoder.computeTargetSize(sourceWidth: 3840, sourceHeight: 2160, maxWidth: 1920)
        #expect(w1 == 1920)
        #expect(h1 == 1080)

        let (w2, h2) = AerialEncoder.computeTargetSize(sourceWidth: 1920, sourceHeight: 1080, maxWidth: 3840)
        #expect(w2 == 1920)
        #expect(h2 == 1080)

        let (w3, h3) = AerialEncoder.computeTargetSize(sourceWidth: 1921, sourceHeight: 1081, maxWidth: nil)
        #expect(w3 % 2 == 0)
        #expect(h3 % 2 == 0)
    }

    // MARK: - AerialCatalog Tests

    @Test("Catalog parses localized names and sorts by preferredOrder")
    func parseCatalogLocalizedOrdering() throws {
        let entriesJSON = """
        {
          "assets": [
            {
              "id": "SLOT-B",
              "categories": ["A33A55D9-EDEA-4596-A850-6C10B54FBBB5"],
              "localizedNameKey": "KEY_B",
              "accessibilityLabel": "Tahoe Day",
              "preferredOrder": 1
            },
            {
              "id": "SLOT-A",
              "categories": ["A33A55D9-EDEA-4596-A850-6C10B54FBBB5"],
              "localizedNameKey": "KEY_A",
              "accessibilityLabel": "Golden Gate Sunset",
              "preferredOrder": 0
            },
            {
              "id": "IGNORED-DYNAMIC",
              "categories": ["dynamic-aerials"],
              "localizedNameKey": "KEY_DYN",
              "accessibilityLabel": "Dynamic",
              "preferredOrder": 0
            }
          ]
        }
        """.data(using: .utf8)!

        let loctableDict: [String: Any] = [
            "zh_TW": ["KEY_A": "金門大橋夕陽", "KEY_B": "太浩湖白天"],
            "en": ["KEY_A": "Golden Gate Sunset", "KEY_B": "Tahoe Day"]
        ]
        let loctableData = try PropertyListSerialization.data(fromPropertyList: loctableDict, format: .binary, options: 0)
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("skyloop-cat-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let slotsZH = try AerialCatalog.parseCatalog(
            entriesData: entriesJSON,
            loctableData: loctableData,
            thumbnailsDir: tmpDir,
            videosDirectory: tmpDir,
            languageCode: "zh_TW"
        )
        #expect(slotsZH.count == 2)
        #expect(slotsZH[0].id == "SLOT-A")
        #expect(slotsZH[0].localizedName == "金門大橋夕陽")
        #expect(slotsZH[1].localizedName == "太浩湖白天")

        let slotsEN = try AerialCatalog.parseCatalog(
            entriesData: entriesJSON,
            loctableData: loctableData,
            thumbnailsDir: tmpDir,
            videosDirectory: tmpDir,
            languageCode: "en"
        )
        #expect(slotsEN[0].localizedName == "Golden Gate Sunset")
    }

    @Test("Real macOS system catalog loads localized slots when present")
    func loadRealSystemCatalogIfPresent() throws {
        guard let source = AerialCatalog.detectManifestSource() else { return }
        let slots = try AerialCatalog.loadSlots(languageCode: "zh_TW")
        #expect(slots.count > 20)
        let landscapes = slots.filter { $0.category == .landscapes }
        #expect(!landscapes.isEmpty)
        if source.isModernMacOS {
            #expect(landscapes.first?.thumbnailURL != nil)
        }
    }

    // MARK: - BackupStore & SlotManager Lifecycle Tests

    @Test("Backup, overwrite, and restore preserve original official file")
    func slotManagerBackupReplaceAndRestoreLifecycle() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("skyloop-slot-\(UUID().uuidString)")
        let videosDir = root.appendingPathComponent("videos", isDirectory: true)
        let storeDir = root.appendingPathComponent("store", isDirectory: true)
        try FileManager.default.createDirectory(at: videosDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let store = BackupStore(baseDirectory: storeDir)
        let target = SlotInstallTarget(videosDirectory: videosDir, requiresPrivilegeFallback: false, isModernMacOS: true)
        let manager = SlotManager(backupStore: store, target: target)

        let slotID = "11111111-2222-3333-4444-555555555555"
        let officialData = Data("OFFICIAL-APPLE-AERIAL".utf8)
        let customData1 = Data("CUSTOM-VIDEO-1".utf8)
        let customData2 = Data("CUSTOM-VIDEO-2".utf8)

        let slotURL = manager.videoURL(for: slotID)
        try officialData.write(to: slotURL)

        let src1 = root.appendingPathComponent("custom1.mov")
        let src2 = root.appendingPathComponent("custom2.mov")
        try customData1.write(to: src1)
        try customData2.write(to: src2)

        try manager.installPreparedMOV(
            movURL: src1,
            sourceFileName: "custom1.mp4",
            into: slotID,
            width: 3840,
            height: 2160,
            fps: 30,
            fileSize: Int64(customData1.count),
            restartServices: false
        )
        #expect(try Data(contentsOf: slotURL) == customData1)
        #expect(store.hasBackup(for: slotID))
        #expect(try Data(contentsOf: store.backupURL(for: slotID)) == officialData)
        #expect(store.loadRecords()[slotID]?.sourceFileName == "custom1.mp4")

        // 第二次替換不覆蓋原本官方備份
        try manager.installPreparedMOV(
            movURL: src2,
            sourceFileName: "custom2.mp4",
            into: slotID,
            width: 3840,
            height: 2160,
            fps: 60,
            fileSize: Int64(customData2.count),
            restartServices: false
        )
        #expect(try Data(contentsOf: slotURL) == customData2)
        #expect(try Data(contentsOf: store.backupURL(for: slotID)) == officialData)
        #expect(store.loadRecords()[slotID]?.sourceFileName == "custom2.mp4")

        // 還原恢復官方原檔
        try manager.restoreSlot(slotID, restartServices: false)
        #expect(try Data(contentsOf: slotURL) == officialData)
        #expect(store.loadRecords()[slotID] == nil)
        #expect(!store.hasBackup(for: slotID))

        // 原本未下載的雲端位置：替換後還原應刪除自訂檔
        let cloudSlotID = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
        try manager.installPreparedMOV(
            movURL: src1,
            sourceFileName: "cloud-custom.mp4",
            into: cloudSlotID,
            width: 1920,
            height: 1080,
            fps: 60,
            fileSize: Int64(customData1.count),
            restartServices: false
        )
        #expect(FileManager.default.fileExists(atPath: manager.videoURL(for: cloudSlotID).path))
        #expect(!store.hasBackup(for: cloudSlotID))

        try manager.restoreSlot(cloudSlotID, restartServices: false)
        #expect(!FileManager.default.fileExists(atPath: manager.videoURL(for: cloudSlotID).path))
        #expect(store.loadRecords()[cloudSlotID] == nil)
    }

    @Test("SlotManager rejects path traversal and non-UUID slot IDs")
    func slotManagerRejectsPathTraversal() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("skyloop-sec-\(UUID().uuidString)")
        let videosDir = root.appendingPathComponent("videos", isDirectory: true)
        let storeDir = root.appendingPathComponent("store", isDirectory: true)
        try FileManager.default.createDirectory(at: videosDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let victim = root.appendingPathComponent("myvideo.mov")
        try Data("DO-NOT-DELETE".utf8).write(to: victim)

        let manager = SlotManager(
            backupStore: BackupStore(baseDirectory: storeDir),
            target: SlotInstallTarget(videosDirectory: videosDir, requiresPrivilegeFallback: false, isModernMacOS: true)
        )

        let badIDs = [
            "../myvideo",
            "../../../../Desktop/myvideo",
            "4207734D-74FE-4F92-B5E1-6EC8DEE24A15/../../myvideo",
            "not-a-uuid",
            ""
        ]
        for bad in badIDs {
            #expect(throws: SkyLoopError.self) {
                _ = try SlotManager.validateSlotID(bad)
            }
            #expect(throws: SkyLoopError.self) {
                try manager.restoreSlot(bad, restartServices: false)
            }
        }
        // 確認目標目錄外的檔案完好無損
        #expect(FileManager.default.fileExists(atPath: victim.path))
    }
}
