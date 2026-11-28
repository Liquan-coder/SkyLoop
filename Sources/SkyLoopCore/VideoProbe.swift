import AVFoundation
import CoreMedia
import Foundation

public enum VideoProbe {
    public static func probe(url: URL) async throws -> VideoMetadata {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard let track = tracks.first else {
            throw SkyLoopError.noVideoTrack
        }

        let naturalSize = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(transform)
        let width = Int(abs(transformedRect.width).rounded())
        let height = Int(abs(transformedRect.height).rounded())
        guard width > 0, height > 0 else {
            throw SkyLoopError.invalidDimensions
        }

        let nominalFPS = try await track.load(.nominalFrameRate)
        let fps = nominalFPS > 0 ? Double(nominalFPS) : 30.0
        let duration = CMTimeGetSeconds(try await asset.load(.duration))
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

        var codec = "unknown"
        if let descs = try? await track.load(.formatDescriptions), let first = descs.first {
            let subType = CMFormatDescriptionGetMediaSubType(first)
            codec = fourCCString(subType)
        }

        let atomReport = (try? MOVAtomInspector.inspect(url: url))
            ?? MOVAtomReport(videoCodec: codec, hasTSCL: false, hasTSAS: false, hasCSGM: false)

        return VideoMetadata(
            url: url,
            width: width,
            height: height,
            fps: fps,
            duration: duration.isFinite ? max(0, duration) : 0,
            fileSize: fileSize,
            codec: codec,
            atomReport: atomReport
        )
    }

    private static func fourCCString(_ code: FourCharCode) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xff),
            UInt8((code >> 16) & 0xff),
            UInt8((code >> 8) & 0xff),
            UInt8(code & 0xff)
        ]
        return String(bytes: bytes, encoding: .isoLatin1) ?? "unknown"
    }
}
