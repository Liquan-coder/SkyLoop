# SkyLoop

Native macOS live wallpaper & lock-screen video converter and slot manager — **zero background daemon, zero third-party dependencies, no SIP disable required**.

[繁體中文說明 (Traditional Chinese)](./README.zh-TW.md)

## Why SkyLoop?

When you convert a regular `.mp4`/`.mov` with `ffmpeg` and place it into macOS's native Aerial wallpaper folder, the desktop still image appears fine, but locking or unlocking the screen often produces a **black screen**.

In system logs, `WallpaperAerialsExtension` fails with:

```text
Error Domain=WallpaperExtensionKit.VideoSampleReadingErrors Code=4
```

This happens because macOS's native lock-screen video player expects **HEVC Main 10 (`hvc1`, 10-bit)** `.mov` containers with **HEVC temporal sub-layer atoms** (`sgpd 'tscl'`, `sgpd 'tsas'`, and `csgm`) so it can smoothly ramp playback speed up and down during lock/unlock transitions.

**SkyLoop** uses Apple's public `AVFoundation` and `VideoToolbox` frameworks (`kVTProfileLevel_HEVC_Main10_AutoLevel` + `kVTCompressionPropertyKey_BaseLayerFrameRate`) to hardware-encode compatible `.mov` files, verifies the temporal-layer atoms automatically, backs up your original official aerials, and installs your custom loops cleanly into macOS's native wallpaper pipeline.

Once applied, **you can quit SkyLoop completely** — macOS plays your wallpaper natively with hardware decoding and zero background RAM/battery overhead.

## Features

- **Native SwiftUI GUI (`SkyLoop.app`)**:
  - Visual browser of macOS's built-in aerial slots using offline official thumbnails and localized names (English / Traditional Chinese + automatic system language detection).
  - Drag & drop `.mp4` / `.mov` / `.m4v` with muted seamless loop preview and source metadata readout.
  - Configurable bitrate, resolution cap, and FPS cap — or export-only `.mov` mode.
  - Automatic post-encode verification (`hvc1` + `tscl` / `tsas` / `csgm`).
  - Automatic `SourceURL` extended attribute tagging matching Apple's manifest so macOS 26/27 does **not** silently re-download and overwrite your custom video when selected.
  - Automatic APFS backup before overwriting + one-click restore to official Apple aerials.
  - Supports both **macOS 26/27** (`~/Library/Application Support/com.apple.wallpaper/aerials/videos/`, no admin password needed) and **macOS 14/15** (`/Library/Application Support/com.apple.idleassetsd/Customer/4KSDR240FPS/`).
- **Command-Line Tool (`skyloop`)**:
  - `skyloop convert` — Convert any video to lock-screen-safe HEVC Main 10 `.mov`
  - `skyloop inspect` — Verify whether a `.mov` has `hvc1`, `tscl`, `tsas`, and `csgm`
  - `skyloop list` — List macOS aerial slots with localized names and custom status
  - `skyloop install` — Convert, verify, backup, install into a slot, and restart wallpaper services
  - `skyloop restore` — Restore a slot back to the official Apple aerial
  - `skyloop restart` — Restart `WallpaperAerialsExtension` and `WallpaperAgent`

## Download & Install

Download the latest ready-to-use **`SkyLoop.dmg`** from [**GitHub Releases**](https://github.com/Liquan-coder/SkyLoop/releases/latest):

1. Open `SkyLoop-v*.dmg` and drag **SkyLoop.app** into **Applications**.
2. Since SkyLoop is an independent open-source app signed ad-hoc (not notarized with a paid Apple Developer ID), macOS Gatekeeper may block the first launch. Clear the quarantine flag once in Terminal:
   ```bash
   xattr -cr /Applications/SkyLoop.app
   ```
3. Launch **SkyLoop** — drop a video, pick an official aerial slot, apply, and quit the app!

## Requirements

- macOS 14.0 (Sonoma) or later (Apple Silicon or Intel with HEVC hardware encoder)
- Xcode Command Line Tools (`xcode-select --install`) to build from source

## Build from Source

```bash
git clone https://github.com/Liquan-coder/SkyLoop.git
cd SkyLoop
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open dist/SkyLoop.app
```

Run tests:

```bash
swift test
```

## CLI Usage

```bash
# Convert a video to a macOS lock-screen-compatible .mov
skyloop convert input.mp4 -o output.mov --bitrate 18 --max-fps 60 --max-width 3840

# Inspect whether a .mov has temporal sub-layer atoms
skyloop inspect output.mov

# List Landscape slots
skyloop list --category landscapes

# Convert and install directly into a slot (with automatic backup)
skyloop install input.mp4 --slot 4207734D-74FE-4F92-B5E1-6EC8DEE24A15

# Restore the original official aerial
skyloop restore 4207734D-74FE-4F92-B5E1-6EC8DEE24A15
```

## Notes & Disclaimer

- SkyLoop is an independent open-source project and is **not affiliated with Apple Inc.**
- No copyrighted videos or wallpapers are included in this repository.
- SkyLoop only uses public macOS SDK APIs (`AVFoundation`, `VideoToolbox`, `CoreMedia`) and operates on user-writable wallpaper cache folders without disabling SIP.
- In System Settings, official slot thumbnails remain Apple's built-in read-only previews; clicking the slot applies your custom video on both Desktop and Lock Screen.

## License

[MIT](./LICENSE)
