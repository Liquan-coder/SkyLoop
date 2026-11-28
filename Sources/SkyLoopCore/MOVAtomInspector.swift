import Foundation

/// 純 Swift ISO-BMFF / QuickTime MOV 原子檢查器
/// 直接跳過 mdat，只解析 moov -> trak -> mdia -> minf -> stbl，檢查大檔也僅需數毫秒
public enum MOVAtomInspector {
    private static let containerTypes: Set<String> = [
        "moov", "trak", "mdia", "minf", "stbl"
    ]

    public static func inspect(url: URL) throws -> MOVAtomReport {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        let fileSize = try handle.seekToEnd()
        var videoCodec: String?
        var hasTSCL = false
        var hasTSAS = false
        var hasCSGM = false

        try walkFile(
            handle: handle,
            start: 0,
            end: fileSize,
            videoCodec: &videoCodec,
            hasTSCL: &hasTSCL,
            hasTSAS: &hasTSAS,
            hasCSGM: &hasCSGM
        )

        return MOVAtomReport(
            videoCodec: videoCodec,
            hasTSCL: hasTSCL,
            hasTSAS: hasTSAS,
            hasCSGM: hasCSGM
        )
    }

    public static func inspect(data: Data) -> MOVAtomReport {
        var videoCodec: String?
        var hasTSCL = false
        var hasTSAS = false
        var hasCSGM = false

        walkData(
            data: data,
            start: 0,
            end: UInt64(data.count),
            videoCodec: &videoCodec,
            hasTSCL: &hasTSCL,
            hasTSAS: &hasTSAS,
            hasCSGM: &hasCSGM
        )

        return MOVAtomReport(
            videoCodec: videoCodec,
            hasTSCL: hasTSCL,
            hasTSAS: hasTSAS,
            hasCSGM: hasCSGM
        )
    }

    private static func walkFile(
        handle: FileHandle,
        start: UInt64,
        end: UInt64,
        videoCodec: inout String?,
        hasTSCL: inout Bool,
        hasTSAS: inout Bool,
        hasCSGM: inout Bool
    ) throws {
        var pos = start
        while pos + 8 <= end {
            try handle.seek(toOffset: pos)
            guard let hdr = try handle.read(upToCount: 8), hdr.count == 8 else { break }

            let size32 = readUInt32BE(hdr, at: 0)
            let type = readFourCC(hdr, at: 4)
            var boxSize = UInt64(size32)
            var headerLen: UInt64 = 8

            if boxSize == 1 {
                guard pos + 16 <= end, let ext = try handle.read(upToCount: 8), ext.count == 8 else { break }
                boxSize = readUInt64BE(ext, at: 0)
                headerLen = 16
            } else if boxSize == 0 {
                boxSize = end - pos
            }

            if boxSize < headerLen || pos + boxSize > end { break }
            let payloadStart = pos + headerLen
            let payloadLen = boxSize - headerLen

            if type == "stsd", payloadLen >= 16 {
                try handle.seek(toOffset: payloadStart)
                if let buf = try handle.read(upToCount: 16), buf.count == 16 {
                    // FullBox (4) + entry_count (4) + entry_size (4) + codec_fourcc (4)
                    let entryCount = readUInt32BE(buf, at: 4)
                    let entrySize = readUInt32BE(buf, at: 8)
                    let codec = readFourCC(buf, at: 12)
                    if entryCount >= 1, entrySize >= 16, (videoCodec == nil || codec == "hvc1") {
                        videoCodec = codec
                    }
                }
            } else if type == "sgpd", payloadLen >= 12 {
                try handle.seek(toOffset: payloadStart)
                let readLen = Int(min(16, payloadLen))
                if let buf = try handle.read(upToCount: readLen), buf.count == readLen {
                    let version = buf[0]
                    let grouping = readFourCC(buf, at: 4)
                    let entryCount: UInt32
                    if version == 0 {
                        entryCount = readUInt32BE(buf, at: 8)
                    } else if buf.count >= 16 {
                        entryCount = readUInt32BE(buf, at: 12)
                    } else {
                        entryCount = 0
                    }
                    if entryCount >= 1 {
                        if grouping == "tscl" { hasTSCL = true }
                        if grouping == "tsas" { hasTSAS = true }
                    }
                }
            } else if type == "csgm", payloadLen >= 16 {
                try handle.seek(toOffset: payloadStart)
                if let buf = try handle.read(upToCount: 8), buf.count == 8 {
                    let grouping = readFourCC(buf, at: 4)
                    if grouping == "tscl" || grouping == "tsas" {
                        hasCSGM = true
                    }
                }
            } else if containerTypes.contains(type) {
                try walkFile(
                    handle: handle,
                    start: payloadStart,
                    end: pos + boxSize,
                    videoCodec: &videoCodec,
                    hasTSCL: &hasTSCL,
                    hasTSAS: &hasTSAS,
                    hasCSGM: &hasCSGM
                )
            }

            pos += boxSize
        }
    }

    private static func walkData(
        data: Data,
        start: UInt64,
        end: UInt64,
        videoCodec: inout String?,
        hasTSCL: inout Bool,
        hasTSAS: inout Bool,
        hasCSGM: inout Bool
    ) {
        var pos = start
        while pos + 8 <= end {
            let offset = Int(pos)
            let size32 = readUInt32BE(data, at: offset)
            let type = readFourCC(data, at: offset + 4)
            var boxSize = UInt64(size32)
            var headerLen: UInt64 = 8

            if boxSize == 1 {
                guard pos + 16 <= end else { break }
                boxSize = readUInt64BE(data, at: offset + 8)
                headerLen = 16
            } else if boxSize == 0 {
                boxSize = end - pos
            }

            if boxSize < headerLen || pos + boxSize > end { break }
            let payloadStart = pos + headerLen
            let payloadLen = boxSize - headerLen

            if type == "stsd", payloadLen >= 16 {
                let pOff = Int(payloadStart)
                let entryCount = readUInt32BE(data, at: pOff + 4)
                let entrySize = readUInt32BE(data, at: pOff + 8)
                let codec = readFourCC(data, at: pOff + 12)
                if entryCount >= 1, entrySize >= 16, (videoCodec == nil || codec == "hvc1") {
                    videoCodec = codec
                }
            } else if type == "sgpd", payloadLen >= 12 {
                let pOff = Int(payloadStart)
                let version = data[data.startIndex + pOff]
                let grouping = readFourCC(data, at: pOff + 4)
                let entryCount: UInt32
                if version == 0 {
                    entryCount = readUInt32BE(data, at: pOff + 8)
                } else if payloadLen >= 16 {
                    entryCount = readUInt32BE(data, at: pOff + 12)
                } else {
                    entryCount = 0
                }
                if entryCount >= 1 {
                    if grouping == "tscl" { hasTSCL = true }
                    if grouping == "tsas" { hasTSAS = true }
                }
            } else if type == "csgm", payloadLen >= 16 {
                let grouping = readFourCC(data, at: Int(payloadStart) + 4)
                if grouping == "tscl" || grouping == "tsas" {
                    hasCSGM = true
                }
            } else if containerTypes.contains(type) {
                walkData(
                    data: data,
                    start: payloadStart,
                    end: pos + boxSize,
                    videoCodec: &videoCodec,
                    hasTSCL: &hasTSCL,
                    hasTSAS: &hasTSAS,
                    hasCSGM: &hasCSGM
                )
            }

            pos += boxSize
        }
    }

    private static func readUInt32BE(_ data: Data, at offset: Int) -> UInt32 {
        let base = data.startIndex + offset
        return (UInt32(data[base]) << 24)
            | (UInt32(data[base + 1]) << 16)
            | (UInt32(data[base + 2]) << 8)
            | UInt32(data[base + 3])
    }

    private static func readUInt64BE(_ data: Data, at offset: Int) -> UInt64 {
        let hi = UInt64(readUInt32BE(data, at: offset))
        let lo = UInt64(readUInt32BE(data, at: offset + 4))
        return (hi << 32) | lo
    }

    private static func readFourCC(_ data: Data, at offset: Int) -> String {
        let base = data.startIndex + offset
        let bytes = [data[base], data[base + 1], data[base + 2], data[base + 3]]
        return String(bytes: bytes, encoding: .isoLatin1) ?? ""
    }
}
