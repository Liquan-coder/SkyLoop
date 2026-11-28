import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Darwin
import Foundation
import SkyLoopCore

// 零相依核心測試執行器（僅需 Xcode Command Line Tools，無需完整 Xcode）
var passed = 0
var failed = 0

func assertTrue(_ cond: Bool, _ msg: String) {
    if !cond {
        fputs("  FAIL: \(msg)\n", stderr)
        failed += 1
    }
}

func assertEqual<T: Equatable>(_ a: T, _ b: T, _ msg: String) {
    if a != b {
        fputs("  FAIL: \(msg) (got \(a), expected \(b))\n", stderr)
        failed += 1
    }
}

func runTest(_ name: String, _ block: () throws -> Void) {
    let beforeFail = failed
    do {
        try block()
    } catch {
        fputs("  FAIL: \(name) threw \(error)\n", stderr)
        failed += 1
    }
    if failed == beforeFail {
        print("  PASS: \(name)")
        passed += 1
    }
}

func runAsyncTest(_ name: String, _ block: @escaping () async throws -> Void) {
    let beforeFail = failed
    let sem = DispatchSemaphore(value: 0)
    Task {
        do {
            try await block()
        } catch {
            fputs("  FAIL: \(name) threw \(error)\n", stderr)
            failed += 1
        }
        sem.signal()
    }
    sem.wait()
    if failed == beforeFail {
        print("  PASS: \(name)")
        passed += 1
    }
}

func makeBox(_ type: String, payload: Data) -> Data {
    var data = Data()
    var size = UInt32(8 + payload.count).bigEndian
    data.append(Data(bytes: &size, count: 4))
    data.append(type.data(using: .isoLatin1)!)
    data.append(payload)
    return data
}

func makeSTSD(codec: String, entryCount: UInt32 = 1) -> Data {
    var payload = Data(count: 4)
    var countBE = entryCount.bigEndian
    payload.append(Data(bytes: &countBE, count: 4))
    var entrySize = UInt32(16).bigEndian
    payload.append(Data(bytes: &entrySize, count: 4))
    payload.append(codec.data(using: .isoLatin1)!)
    payload.append(Data(count: 8))
    return makeBox("stsd", payload: payload)
}

func makeSGPD(grouping: String, version: UInt8 = 1, entryCount: UInt32 = 1) -> Data {
    var payload = Data([version, 0, 0, 0])
    payload.append(grouping.data(using: .isoLatin1)!)
    if version >= 1 {
        var defaultLen = UInt32(20).bigEndian
        payload.append(Data(bytes: &defaultLen, count: 4))
    }
    var countBE = entryCount.bigEndian
    payload.append(Data(bytes: &countBE, count: 4))
    payload.append(Data(count: 4))
    return makeBox("sgpd", payload: payload)
}

func makeCSGM(grouping: String) -> Data {
    var payload = Data(count: 4)
    payload.append(grouping.data(using: .isoLatin1)!)
    payload.append(Data(count: 16))
    return makeBox("csgm", payload: payload)
}

func wrapInMOV(stblChildren: [Data]) -> Data {
    var stblPayload = Data()
    for child in stblChildren { stblPayload.append(child) }
    let stbl = makeBox("stbl", payload: stblPayload)
    let minf = makeBox("minf", payload: stbl)
    let mdia = makeBox("mdia", payload: minf)
    let trak = makeBox("trak", payload: mdia)
    let moov = makeBox("moov", payload: trak)
    var file = makeBox("ftyp", payload: "qt  \0\0\0\0qt  ".data(using: .isoLatin1)!)
    file.append(makeBox("mdat", payload: Data(repeating: 0xAA, count: 4096)))
    file.append(moov)
    return file
}

func createSyntheticMOV(
    at url: URL,
    width: Int = 320,
    height: Int = 180,
    frameCount: Int = 24,
    transform: CGAffineTransform = .identity
) throws {
    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let settings: [String: Any] = [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height
    ]
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    input.transform = transform
    let attrs: [String: Any] = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height
    ]
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attrs)
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)

    for i in 0..<frameCount {
        while !input.isReadyForMoreMediaData { usleep(1_000) }
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb)
        guard let pixelBuffer = pb else { continue }
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        if let base = CVPixelBufferGetBaseAddress(pixelBuffer) {
            let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
            memset(base, Int32((i * 11) % 255), bytesPerRow * height)
        }
        CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
        adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30))
    }

    input.markAsFinished()
    let sem = DispatchSemaphore(value: 0)
    writer.finishWriting { sem.signal() }
    sem.wait()
    guard writer.status == .completed else {
        throw writer.error ?? SkyLoopError.writerFinishFailed("Synthetic MOV failed")
    }
}

print("=== Running SkyLoopCore Self-Tests ===")

runTest("MOVAtomInspector: valid HEVC + tscl/tsas/csgm") {
    let mov = wrapInMOV(stblChildren: [
        makeSTSD(codec: "hvc1"),
        makeSGPD(grouping: "tscl", entryCount: 2),
        makeSGPD(grouping: "tsas", entryCount: 1),
        makeCSGM(grouping: "tscl")
    ])
    let report = MOVAtomInspector.inspect(data: mov)
    assertTrue(report.isLockScreenSafe, "should be lock-screen safe")
    assertEqual(report.videoCodec, "hvc1", "codec")
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("sl-test-\(UUID().uuidString).mov")
    defer { try? FileManager.default.removeItem(at: tmp) }
    try mov.write(to: tmp)
    assertEqual(try MOVAtomInspector.inspect(url: tmp), report, "file inspect matches memory inspect")
}

runTest("MOVAtomInspector: empty sgpd entries and wrong csgm grouping fail") {
    let mov = wrapInMOV(stblChildren: [
        makeSTSD(codec: "hvc1"),
        makeSGPD(grouping: "tscl", entryCount: 0),
        makeSGPD(grouping: "tsas", entryCount: 0),
        makeCSGM(grouping: "sync")
    ])
    let report = MOVAtomInspector.inspect(data: mov)
    assertTrue(!report.isLockScreenSafe, "empty sgpd/wrong csgm should fail")
}

runTest("MOVAtomInspector: ffmpeg MOV missing tscl/tsas/csgm fails") {
    let mov = wrapInMOV(stblChildren: [
        makeSTSD(codec: "hvc1"),
        makeSGPD(grouping: "sync")
    ])
    let report = MOVAtomInspector.inspect(data: mov)
    assertTrue(!report.isLockScreenSafe, "should not be lock-screen safe")
    assertEqual(report.missingAtoms, ["tscl", "tsas", "csgm"], "missingAtoms")
}

runTest("MOVAtomInspector: H.264 MOV fails codec check") {
    let mov = wrapInMOV(stblChildren: [
        makeSTSD(codec: "avc1"),
        makeSGPD(grouping: "tscl"),
        makeSGPD(grouping: "tsas"),
        makeCSGM(grouping: "tscl")
    ])
    let report = MOVAtomInspector.inspect(data: mov)
    assertTrue(!report.isLockScreenSafe, "avc1 should fail")
    assertEqual(report.missingAtoms, ["hvc1"], "missing hvc1")
}

runTest("AerialEncoder.computeTargetSize: aspect ratio and even dimensions") {
    let s1 = AerialEncoder.computeTargetSize(sourceWidth: 3840, sourceHeight: 2160, maxWidth: 1920)
    assertEqual(s1.0, 1920, "w1")
    assertEqual(s1.1, 1080, "h1")
    let s2 = AerialEncoder.computeTargetSize(sourceWidth: 1921, sourceHeight: 1081, maxWidth: nil)
    assertEqual(s2.0 % 2, 0, "even width")
    assertEqual(s2.1 % 2, 0, "even height")
}

runAsyncTest("AerialEncoder: real HEVC Main 10 encode preserves 90-deg orientation & temporal layers") {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("sl-enc-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let inputURL = root.appendingPathComponent("portrait.mov")
    let outputURL = root.appendingPathComponent("portrait-out.mov")
    let rotate90 = CGAffineTransform(rotationAngle: .pi / 2)
    try createSyntheticMOV(at: inputURL, width: 320, height: 180, frameCount: 24, transform: rotate90)

    let result = try await AerialEncoder.encode(
        inputURL: inputURL,
        outputURL: outputURL,
        options: EncodeOptions(bitrateMbps: 4)
    )
    assertTrue(result.atomReport.isLockScreenSafe, "real encode passes lock-screen check")
    assertEqual(result.width, 180, "reported displayed width for 90-deg portrait")
    assertEqual(result.height, 320, "reported displayed height for 90-deg portrait")

    let outAsset = AVURLAsset(url: outputURL)
    let outTrack = try await outAsset.loadTracks(withMediaType: .video).first
    let outTransform = try await outTrack?.load(.preferredTransform)
    assertTrue(outTransform != nil, "output track has transform")
    if let t = outTransform {
        assertTrue(abs(t.b - rotate90.b) < 0.01 && abs(t.c - rotate90.c) < 0.01, "90-deg rotation preserved")
    }
}

runAsyncTest("AerialEncoder: outer Task.cancel() cancels hardware encode & cleans up output") {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("sl-cancel-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let inputURL = root.appendingPathComponent("cancel-in.mov")
    let outputURL = root.appendingPathComponent("cancel-out.mov")
    try createSyntheticMOV(at: inputURL, width: 320, height: 180, frameCount: 30)

    let task = Task {
        try await AerialEncoder.encode(inputURL: inputURL, outputURL: outputURL)
    }
    task.cancel()

    var cancelled = false
    do {
        _ = try await task.value
    } catch is CancellationError {
        cancelled = true
    } catch SkyLoopError.cancelled {
        cancelled = true
    }
    assertTrue(cancelled, "encode should throw cancellation")
    assertTrue(!FileManager.default.fileExists(atPath: outputURL.path), "incomplete output file cleaned up")
}

runTest("AerialCatalog: parse localized entries.json & real system manifest") {
    let entriesJSON = """
    {
      "assets": [
        {"id": "B", "categories": ["A33A55D9-EDEA-4596-A850-6C10B54FBBB5"], "localizedNameKey": "KB", "accessibilityLabel": "Tahoe Day", "preferredOrder": 1},
        {"id": "A", "categories": ["A33A55D9-EDEA-4596-A850-6C10B54FBBB5"], "localizedNameKey": "KA", "accessibilityLabel": "Golden Gate Sunset", "preferredOrder": 0}
      ]
    }
    """.data(using: .utf8)!
    let loctableData = try PropertyListSerialization.data(
        fromPropertyList: ["zh_TW": ["KA": "金門大橋夕陽", "KB": "太浩湖白天"]],
        format: .binary,
        options: 0
    )
    let tmp = FileManager.default.temporaryDirectory
    let slots = try AerialCatalog.parseCatalog(
        entriesData: entriesJSON,
        loctableData: loctableData,
        thumbnailsDir: tmp,
        videosDirectory: tmp,
        languageCode: "zh_TW"
    )
    assertEqual(slots.count, 2, "parsed count")
    assertEqual(slots[0].localizedName, "金門大橋夕陽", "first sorted zh_TW")

    let realSlots = try AerialCatalog.loadSlots(languageCode: "zh_TW")
    assertTrue(realSlots.count > 100, "real system catalog count > 100")
    let landscapes = realSlots.filter { $0.category == .landscapes }
    assertEqual(landscapes.first?.localizedName, "金門大橋夕陽", "first real landscape")
    assertTrue(landscapes.first?.thumbnailURL != nil, "official thumbnail exists")
}

runTest("BackupStore & SlotManager: backup, verified SourceURL xattr, restore, cloud restore") {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("sl-mgr-\(UUID().uuidString)")
    let videosDir = root.appendingPathComponent("videos", isDirectory: true)
    let storeDir = root.appendingPathComponent("store", isDirectory: true)
    try FileManager.default.createDirectory(at: videosDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let store = BackupStore(baseDirectory: storeDir)
    let manager = SlotManager(
        backupStore: store,
        target: SlotInstallTarget(videosDirectory: videosDir, requiresPrivilegeFallback: false, isModernMacOS: true)
    )

    let slot1 = "11111111-2222-3333-4444-555555555555"
    let cloudSlot = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
    let official = Data("OFFICIAL".utf8)
    let c1 = Data("CUSTOM1".utf8)
    let c2 = Data("CUSTOM2".utf8)
    try official.write(to: manager.videoURL(for: slot1))
    let src1 = root.appendingPathComponent("c1.mov")
    let src2 = root.appendingPathComponent("c2.mov")
    try c1.write(to: src1)
    try c2.write(to: src2)

    try manager.installPreparedMOV(movURL: src1, sourceFileName: "c1.mp4", into: slot1, remoteSourceURL: "https://example.com/official.mov", width: 3840, height: 2160, fps: 30, fileSize: 7, restartServices: false)
    assertEqual(try Data(contentsOf: manager.videoURL(for: slot1)), c1, "first replace")
    assertEqual(try Data(contentsOf: store.backupURL(for: slot1)), official, "backup saved")
    let xattrLen = getxattr(manager.videoURL(for: slot1).path, "SourceURL", nil, 0, 0, 0)
    assertTrue(xattrLen > 0, "SourceURL xattr written")
    if xattrLen > 0 {
        var buf = Data(count: xattrLen)
        _ = buf.withUnsafeMutableBytes { getxattr(manager.videoURL(for: slot1).path, "SourceURL", $0.baseAddress, xattrLen, 0, 0) }
        assertEqual(String(data: buf, encoding: .utf8), "https://example.com/official.mov", "SourceURL matches")
    }

    try manager.installPreparedMOV(movURL: src2, sourceFileName: "c2.mp4", into: slot1, width: 3840, height: 2160, fps: 60, fileSize: 7, restartServices: false)
    assertEqual(try Data(contentsOf: store.backupURL(for: slot1)), official, "backup not overwritten")

    try manager.restoreSlot(slot1, restartServices: false)
    assertEqual(try Data(contentsOf: manager.videoURL(for: slot1)), official, "restored official")
    assertTrue(store.loadRecords()[slot1] == nil, "record removed")

    try manager.installPreparedMOV(movURL: src1, sourceFileName: "cloud.mp4", into: cloudSlot, width: 1920, height: 1080, fps: 60, fileSize: 7, restartServices: false)
    try manager.restoreSlot(cloudSlot, restartServices: false)
    assertTrue(!FileManager.default.fileExists(atPath: manager.videoURL(for: cloudSlot).path), "cloud custom removed")
}

runTest("SlotManager security: reject path traversal & non-UUID slot IDs") {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("sl-sec-\(UUID().uuidString)")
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

    for bad in ["../myvideo", "../../../../Desktop/myvideo", "4207734D-74FE-4F92-B5E1-6EC8DEE24A15/../../myvideo", "not-a-uuid", ""] {
        var threw = false
        do {
            try manager.restoreSlot(bad, restartServices: false)
        } catch SkyLoopError.invalidSlotID {
            threw = true
        }
        assertTrue(threw, "should reject bad slotID: \(bad)")
    }
    assertTrue(FileManager.default.fileExists(atPath: victim.path), "victim file outside videosDir must remain untouched")
}

print("Summary: \(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
