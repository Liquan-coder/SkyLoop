import Foundation
import SkyLoopCore

@main
struct SkyLoopCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let subcommand = args.first else {
            printUsage()
            exit(0)
        }

        let rest = Array(args.dropFirst())
        do {
            switch subcommand {
            case "-h", "--help", "help":
                printUsage()
            case "convert":
                try await runConvert(rest)
            case "inspect":
                try runInspect(rest)
            case "list":
                try runList(rest)
            case "install":
                try await runInstall(rest)
            case "restore":
                try runRestore(rest)
            case "restart":
                WallpaperService.restartWallpaperProcesses()
                print("Restarted WallpaperAerialsExtension and WallpaperAgent.")
            default:
                fputs("Unknown command: \(subcommand)\n\n", stderr)
                printUsage()
                exit(1)
            }
        } catch {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    static func printUsage() {
        print("""
        SkyLoop CLI — Native macOS Aerial Wallpaper Converter & Slot Manager

        USAGE:
          skyloop convert <input> -o <output.mov> [--bitrate 18] [--max-width 3840|1920] [--max-fps 60|30]
          skyloop inspect <file.mov>
          skyloop list [--category landscapes|cities|underwater|space] [--custom-only] [--lang zh-TW|en]
          skyloop install <input> --slot <UUID> [--bitrate 18] [--max-width 3840|1920] [--max-fps 60|30] [--no-restart]
          skyloop restore <UUID> [--no-restart]
          skyloop restart
        """)
    }

    static func parseEncodeOptions(_ args: [String]) -> EncodeOptions {
        var opts = EncodeOptions()
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--bitrate":
                if i + 1 < args.count, let v = Int(args[i + 1]) {
                    opts.bitrateMbps = max(4, min(40, v))
                    i += 1
                }
            case "--max-width":
                if i + 1 < args.count, let v = Int(args[i + 1]) {
                    if v <= 1920 { opts.resolutionCap = .fhd1080p }
                    else if v <= 3840 { opts.resolutionCap = .uhd4K }
                    else { opts.resolutionCap = .original }
                    i += 1
                }
            case "--max-fps":
                if i + 1 < args.count, let v = Int(args[i + 1]) {
                    if v <= 30 { opts.fpsCap = .fps30 }
                    else if v <= 60 { opts.fpsCap = .fps60 }
                    else { opts.fpsCap = .original }
                    i += 1
                }
            case "--max-seconds":
                if i + 1 < args.count, let v = Double(args[i + 1]) {
                    opts.maxDurationSeconds = v
                    i += 1
                }
            default:
                break
            }
            i += 1
        }
        return opts
    }

    static func runConvert(_ args: [String]) async throws {
        guard let inputPath = args.first, !inputPath.hasPrefix("-") else {
            fputs("Usage: skyloop convert <input> -o <output.mov> [options]\n", stderr)
            exit(1)
        }
        var outputPath: String?
        for idx in 0..<(args.count - 1) where args[idx] == "-o" || args[idx] == "--output" {
            outputPath = args[idx + 1]
        }
        guard let outPath = outputPath else {
            fputs("Missing required option: -o <output.mov>\n", stderr)
            exit(1)
        }

        let inputURL = URL(fileURLWithPath: inputPath)
        let outputURL = URL(fileURLWithPath: outPath)
        let options = parseEncodeOptions(args)

        print("Encoding \(inputURL.lastPathComponent) -> \(outputURL.path) ...")
        let result = try await AerialEncoder.encode(inputURL: inputURL, outputURL: outputURL, options: options) { p in
            let pct = Int((p * 100).rounded())
            print("\rProgress: \(pct)%", terminator: "")
            fflush(stdout)
        }
        print("\rProgress: 100%")
        print("Done! \(result.width)x\(result.height) @ \(Int(result.fps.rounded()))fps, \(result.frameCount) frames, \(formatBytes(result.outputSize))")
        print("Verified: codec=\(result.atomReport.videoCodec ?? "nil") tscl=\(result.atomReport.hasTSCL) tsas=\(result.atomReport.hasTSAS) csgm=\(result.atomReport.hasCSGM)")
    }

    static func runInspect(_ args: [String]) throws {
        guard let filePath = args.first else {
            fputs("Usage: skyloop inspect <file.mov>\n", stderr)
            exit(1)
        }
        let url = URL(fileURLWithPath: filePath)
        let report = try MOVAtomInspector.inspect(url: url)
        print("File: \(url.path)")
        print("  Codec: \(report.videoCodec ?? "unknown")")
        print("  tscl : \(report.hasTSCL ? "YES" : "NO")")
        print("  tsas : \(report.hasTSAS ? "YES" : "NO")")
        print("  csgm : \(report.hasCSGM ? "YES" : "NO")")
        print("  Lock-screen safe: \(report.isLockScreenSafe ? "PASS" : "FAIL (missing: \(report.missingAtoms.joined(separator: ", ")))")")
        if !report.isLockScreenSafe {
            exit(2)
        }
    }

    static func runList(_ args: [String]) throws {
        var categoryFilter: AerialCategory?
        var customOnly = false
        var lang: String?

        var i = 0
        while i < args.count {
            switch args[i] {
            case "--category", "-c":
                if i + 1 < args.count {
                    categoryFilter = AerialCategory.fromCLIKey(args[i + 1])
                    i += 1
                }
            case "--custom-only":
                customOnly = true
            case "--lang":
                if i + 1 < args.count {
                    lang = args[i + 1]
                    i += 1
                }
            default:
                break
            }
            i += 1
        }

        let store = BackupStore()
        let records = store.loadRecords()
        var slots = try AerialCatalog.loadSlots(languageCode: lang, customRecords: records)
        if let cat = categoryFilter {
            slots = slots.filter { $0.category == cat }
        }
        if customOnly {
            slots = slots.filter { $0.isCustomized }
        }

        for slot in slots {
            let status: String
            if let rec = slot.customRecord {
                status = "[CUSTOM: \(rec.sourceFileName)]"
            } else if slot.isDownloaded {
                status = "[downloaded]"
            } else {
                status = "[cloud]"
            }
            print("\(slot.id)  [\(slot.category.cliKey)]  \(slot.localizedName) (\(slot.englishName))  \(status)")
        }
        print("Total: \(slots.count) slots")
    }

    static func runInstall(_ args: [String]) async throws {
        guard let inputPath = args.first, !inputPath.hasPrefix("-") else {
            fputs("Usage: skyloop install <input> --slot <UUID> [options]\n", stderr)
            exit(1)
        }
        var slotID: String?
        var restart = true
        for idx in 0..<args.count {
            if (args[idx] == "--slot" || args[idx] == "-s"), idx + 1 < args.count {
                slotID = args[idx + 1]
            } else if args[idx] == "--no-restart" {
                restart = false
            }
        }
        guard let rawSlot = slotID else {
            fputs("Missing required option: --slot <UUID>\n", stderr)
            exit(1)
        }
        let targetSlot = try SlotManager.validateSlotID(rawSlot)

        let inputURL = URL(fileURLWithPath: inputPath)
        let options = parseEncodeOptions(args)
        let manager = SlotManager()

        print("Converting and installing \(inputURL.lastPathComponent) -> slot \(targetSlot) ...")
        let result = try await manager.convertAndInstall(
            sourceURL: inputURL,
            into: targetSlot,
            options: options,
            restartServices: restart
        ) { p in
            let pct = Int((p * 100).rounded())
            print("\rProgress: \(pct)%", terminator: "")
            fflush(stdout)
        }
        print("\rProgress: 100%")
        print("Installed! \(result.width)x\(result.height) @ \(Int(result.fps.rounded()))fps (\(formatBytes(result.outputSize)))")
    }

    static func runRestore(_ args: [String]) throws {
        guard let rawSlotID = args.first, !rawSlotID.hasPrefix("-") else {
            fputs("Usage: skyloop restore <UUID> [--no-restart]\n", stderr)
            exit(1)
        }
        let slotID = try SlotManager.validateSlotID(rawSlotID)
        let restart = !args.contains("--no-restart")
        let manager = SlotManager()
        try manager.restoreSlot(slotID, restartServices: restart)
        print("Restored slot \(slotID).")
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
