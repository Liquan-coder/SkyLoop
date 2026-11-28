import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

/// 使用 macOS 原生 AVFoundation + VideoToolbox 轉檔為鎖定畫面相容之 HEVC Main 10 (.mov)
/// 關鍵：開啟 kVTCompressionPropertyKey_BaseLayerFrameRate，讓 MOV 寫入 tscl / tsas / csgm 時間分層原子
public enum AerialEncoder {
    private final class EncodeContext: @unchecked Sendable {
        let writer: AVAssetWriter
        let writerInput: AVAssetWriterInput
        var startedSession = false
        var encodedCount = 0
        var errorMessage: String?

        init(writer: AVAssetWriter, writerInput: AVAssetWriterInput) {
            self.writer = writer
            self.writerInput = writerInput
        }
    }

    public static func encode(
        inputURL: URL,
        outputURL: URL,
        options: EncodeOptions = EncodeOptions(),
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> EncodeResult {
        let asset = AVURLAsset(url: inputURL)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard let track = tracks.first else {
            throw SkyLoopError.noVideoTrack
        }

        let naturalSize = try await track.load(.naturalSize)
        let sourceWidth = Int(abs(naturalSize.width).rounded())
        let sourceHeight = Int(abs(naturalSize.height).rounded())
        guard sourceWidth > 0, sourceHeight > 0 else {
            throw SkyLoopError.invalidDimensions
        }

        let sourceFPSRaw = try await track.load(.nominalFrameRate)
        let sourceFPS = sourceFPSRaw > 0 ? Double(sourceFPSRaw) : 30.0
        let totalDuration = CMTimeGetSeconds(try await asset.load(.duration))
        let targetDuration = options.maxDurationSeconds.map { min($0, totalDuration) } ?? totalDuration

        // 計算目標解析度（維持比例且為偶數，滿足 4:2:0 編碼要求）
        let (targetWidth, targetHeight) = computeTargetSize(
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            maxWidth: options.resolutionCap.maxWidth
        )

        // 計算目標 FPS 與最小影格間隔
        let targetFPS: Double
        if let cap = options.fpsCap.maxFPS, sourceFPS > cap + 0.5 {
            targetFPS = cap
        } else {
            targetFPS = sourceFPS
        }

        return try await Task.detached(priority: .userInitiated) {
            try performEncode(
                asset: asset,
                track: track,
                outputURL: outputURL,
                targetWidth: targetWidth,
                targetHeight: targetHeight,
                targetFPS: targetFPS,
                sourceFPS: sourceFPS,
                targetDuration: targetDuration,
                options: options,
                onProgress: onProgress
            )
        }.value
    }

    public static func computeTargetSize(
        sourceWidth: Int,
        sourceHeight: Int,
        maxWidth: Int?
    ) -> (Int, Int) {
        guard let cap = maxWidth, sourceWidth > cap else {
            return (makeEven(sourceWidth), makeEven(sourceHeight))
        }
        let scale = Double(cap) / Double(sourceWidth)
        let scaledW = makeEven(cap)
        let scaledH = max(2, makeEven(Int((Double(sourceHeight) * scale).rounded())))
        return (scaledW, scaledH)
    }

    private static func makeEven(_ value: Int) -> Int {
        max(2, value & ~1)
    }

    private static func performEncode(
        asset: AVURLAsset,
        track: AVAssetTrack,
        outputURL: URL,
        targetWidth: Int,
        targetHeight: Int,
        targetFPS: Double,
        sourceFPS: Double,
        targetDuration: Double,
        options: EncodeOptions,
        onProgress: (@Sendable (Double) -> Void)?
    ) throws -> EncodeResult {
        try? FileManager.default.removeItem(at: outputURL)
        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let reader = try AVAssetReader(asset: asset)
        if let maxSec = options.maxDurationSeconds {
            reader.timeRange = CMTimeRange(
                start: .zero,
                duration: CMTime(seconds: maxSec, preferredTimescale: 600)
            )
        }

        let readerSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,
            kCVPixelBufferWidthKey as String: targetWidth,
            kCVPixelBufferHeightKey as String: targetHeight
        ]
        let readerOutput = AVAssetReaderTrackOutput(track: track, outputSettings: readerSettings)
        readerOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(readerOutput) else {
            throw SkyLoopError.readerStartFailed("Cannot add reader track output")
        }
        reader.add(readerOutput)

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil)
        writerInput.expectsMediaDataInRealTime = false
        writerInput.mediaTimeScale = 600
        guard writer.canAdd(writerInput) else {
            throw SkyLoopError.writerStartFailed("Cannot add passthrough writer input")
        }
        writer.add(writerInput)

        guard reader.startReading() else {
            throw SkyLoopError.readerStartFailed(reader.error?.localizedDescription ?? "Unknown error")
        }
        guard writer.startWriting() else {
            throw SkyLoopError.writerStartFailed(writer.error?.localizedDescription ?? "Unknown error")
        }

        let ctx = EncodeContext(writer: writer, writerInput: writerInput)
        let ctxPtr = Unmanaged.passRetained(ctx).toOpaque()
        defer { Unmanaged<EncodeContext>.fromOpaque(ctxPtr).release() }

        let callback: VTCompressionOutputCallback = { refcon, _, status, _, sampleBuffer in
            guard let refcon else { return }
            let context = Unmanaged<EncodeContext>.fromOpaque(refcon).takeUnretainedValue()
            if status != noErr {
                context.errorMessage = "VTCompressionOutputCallback OSStatus \(status)"
                return
            }
            guard let sb = sampleBuffer else { return }
            if !context.startedSession {
                context.writer.startSession(atSourceTime: .zero)
                context.startedSession = true
            }
            while !context.writerInput.isReadyForMoreMediaData {
                usleep(1_000)
            }
            if !context.writerInput.append(sb) {
                context.errorMessage = context.writer.error?.localizedDescription ?? "AVAssetWriter append failed"
                return
            }
            context.encodedCount += 1
        }

        var sessionOpt: VTCompressionSession?
        let encoderSpec: [String: Any] = [
            kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder as String: true
        ]
        let createStatus = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: Int32(targetWidth),
            height: Int32(targetHeight),
            codecType: kCMVideoCodecType_HEVC,
            encoderSpecification: encoderSpec as CFDictionary,
            imageBufferAttributes: nil,
            compressedDataAllocator: nil,
            outputCallback: callback,
            refcon: ctxPtr,
            compressionSessionOut: &sessionOpt
        )
        guard createStatus == noErr, let session = sessionOpt else {
            throw SkyLoopError.encoderCreateFailed(createStatus)
        }
        defer { VTCompressionSessionInvalidate(session) }

        func setProp(_ key: CFString, _ value: CFTypeRef, required: Bool = false) throws {
            let st = VTSessionSetProperty(session, key: key, value: value)
            if st != noErr && required {
                throw SkyLoopError.encoderPropertyFailed(key as String, st)
            }
        }

        let bitrateBps = options.bitrateMbps * 1_000_000
        try setProp(kVTCompressionPropertyKey_RealTime, kCFBooleanFalse)
        try setProp(kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_HEVC_Main10_AutoLevel, required: true)
        try setProp(kVTCompressionPropertyKey_AverageBitRate, NSNumber(value: bitrateBps))
        try setProp(kVTCompressionPropertyKey_ExpectedFrameRate, NSNumber(value: targetFPS))
        try setProp(kVTCompressionPropertyKey_MaxKeyFrameInterval, NSNumber(value: max(15, Int((targetFPS * 2.0).rounded()))))
        try setProp(kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanTrue)
        try setProp(kVTCompressionPropertyKey_AllowTemporalCompression, kCFBooleanTrue)
        // 核心設定：啟用雙層時間分層（Base Layer = 一半 FPS），寫出 tscl / tsas / csgm
        try setProp(kVTCompressionPropertyKey_BaseLayerFrameRate, NSNumber(value: max(1.0, targetFPS / 2.0)))
        try setProp(kVTCompressionPropertyKey_ColorPrimaries, kCVImageBufferColorPrimaries_ITU_R_709_2)
        try setProp(kVTCompressionPropertyKey_TransferFunction, kCVImageBufferTransferFunction_ITU_R_709_2)
        try setProp(kVTCompressionPropertyKey_YCbCrMatrix, kCVImageBufferYCbCrMatrix_ITU_R_709_2)

        let prepStatus = VTCompressionSessionPrepareToEncodeFrames(session)
        guard prepStatus == noErr else {
            throw SkyLoopError.encoderCreateFailed(prepStatus)
        }

        let shouldDropFrames = targetFPS < sourceFPS - 0.5
        let minFrameInterval = shouldDropFrames ? (1.0 / targetFPS) : 0.0
        var lastSubmittedPTS: Double = -1.0
        let fixedFrameDuration = CMTime(seconds: 1.0 / targetFPS, preferredTimescale: 600)

        onProgress?(0.0)
        var submitted = 0

        while let sampleBuffer = readerOutput.copyNextSampleBuffer() {
            if Task.isCancelled {
                reader.cancelReading()
                writer.cancelWriting()
                try? FileManager.default.removeItem(at: outputURL)
                throw SkyLoopError.cancelled
            }
            if let err = ctx.errorMessage {
                reader.cancelReading()
                writer.cancelWriting()
                throw SkyLoopError.writerFinishFailed(err)
            }
            guard let imgBuf = CMSampleBufferGetImageBuffer(sampleBuffer) else { continue }
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            let ptsSeconds = CMTimeGetSeconds(pts)

            if shouldDropFrames && lastSubmittedPTS >= 0 && (ptsSeconds - lastSubmittedPTS) < (minFrameInterval * 0.92) {
                continue
            }
            lastSubmittedPTS = ptsSeconds

            let dur = shouldDropFrames ? fixedFrameDuration : CMSampleBufferGetDuration(sampleBuffer)
            let status = VTCompressionSessionEncodeFrame(
                session,
                imageBuffer: imgBuf,
                presentationTimeStamp: pts,
                duration: dur,
                frameProperties: nil,
                sourceFrameRefcon: nil,
                infoFlagsOut: nil
            )
            if status != noErr {
                throw SkyLoopError.encodeFrameFailed(status)
            }
            submitted += 1
            if targetDuration > 0 && submitted % 6 == 0 {
                let p = min(0.96, max(0.0, ptsSeconds / targetDuration))
                onProgress?(p)
            }
        }

        if reader.status == .failed {
            throw SkyLoopError.readerStartFailed(reader.error?.localizedDescription ?? "Reader failed")
        }

        let completeStatus = VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        if completeStatus != noErr {
            throw SkyLoopError.encodeFrameFailed(completeStatus)
        }

        writerInput.markAsFinished()
        let finishSem = DispatchSemaphore(value: 0)
        writer.finishWriting {
            finishSem.signal()
        }
        finishSem.wait()

        if let err = ctx.errorMessage {
            throw SkyLoopError.writerFinishFailed(err)
        }
        guard writer.status == .completed else {
            throw SkyLoopError.writerFinishFailed(writer.error?.localizedDescription ?? "Writer did not complete")
        }

        // 自動自我檢查 MOV 時間分層結構
        let report = try MOVAtomInspector.inspect(url: outputURL)
        guard report.isLockScreenSafe else {
            throw SkyLoopError.verificationFailed(report)
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: outputURL.path)
        let outSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        onProgress?(1.0)

        return EncodeResult(
            outputURL: outputURL,
            frameCount: ctx.encodedCount,
            outputSize: outSize,
            width: targetWidth,
            height: targetHeight,
            fps: targetFPS,
            atomReport: report
        )
    }
}
