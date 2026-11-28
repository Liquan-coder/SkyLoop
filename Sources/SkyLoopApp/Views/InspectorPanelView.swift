import AppKit
import SkyLoopCore
import SwiftUI
import UniformTypeIdentifiers

struct InspectorPanelView: View {
    @EnvironmentObject var state: AppState
    @State private var isDropTargeted = false
    @State private var didCopyUUID = false

    var body: some View {
        let l10n = state.l10n
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // 1. 選中的目標空拍位置卡片
                targetSlotSection(l10n: l10n)

                Divider()

                // 2. 影片匯入與循環預覽
                importVideoSection(l10n: l10n)

                // 3. 轉檔參數與動作按鈕
                if state.sourceMetadata != nil {
                    encodeOptionsSection(l10n: l10n)
                }

                // 4. 進度與結果橫幅
                if state.isProcessing {
                    progressCard(l10n: l10n)
                } else if let banner = state.banner {
                    bannerCard(banner, l10n: l10n)
                }

                actionButtons(l10n: l10n)
            }
            .padding(18)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private func targetSlotSection(l10n: L10n) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(l10n.selectedSlotSection)
                .font(.headline)

            if let slot = state.selectedSlot {
                HStack(spacing: 12) {
                    if let thumb = state.thumbnailImage(for: slot.thumbnailURL) {
                        Image(nsImage: thumb)
                            .resizable()
                            .aspectRatio(16 / 10, contentMode: .fill)
                            .frame(width: 96, height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(slot.localizedName)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                        Text(slot.englishName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        HStack(spacing: 6) {
                            Text(slot.id.prefix(8) + "…")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Button(didCopyUUID ? l10n.copied : l10n.copyUUID) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(slot.id, forType: .string)
                                didCopyUUID = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                                    didCopyUUID = false
                                }
                            }
                            .buttonStyle(.borderless)
                            .font(.caption2)
                        }
                    }
                    Spacer()
                }

                if let record = slot.customRecord {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(l10n.customReplacedWith)：\(record.sourceFileName)")
                                .font(.caption)
                                .fontWeight(.medium)
                                .lineLimit(1)
                            Text(record.hadOriginalBackup ? l10n.hasBackupTag : l10n.noBackupTag)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            state.restoreSelectedSlot()
                        } label: {
                            Label(l10n.restoreOfficial, systemImage: "arrow.uturn.backward")
                                .font(.caption)
                        }
                        .disabled(state.isProcessing)
                    }
                    .padding(10)
                    .background(Color.purple.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(l10n.selectSlotPromptTitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(l10n.selectSlotPromptBody)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    @ViewBuilder
    private func importVideoSection(l10n: L10n) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(l10n.importVideoSection)
                    .font(.headline)
                Spacer()
                if state.sourceMetadata != nil {
                    Button(l10n.changeFile) {
                        state.pickSourceVideoPanel()
                    }
                    .controlSize(.small)
                    .disabled(state.isProcessing)
                }
            }

            if let meta = state.sourceMetadata {
                VStack(spacing: 10) {
                    LoopVideoPlayerView(url: meta.url)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                        )

                    Text(meta.url.lastPathComponent)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    // 4 格清楚呈現核心規格數字（無須心算）
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        statTile(title: l10n.statResolution, value: "\(meta.width) × \(meta.height)")
                        statTile(title: l10n.statFPS, value: String(format: "%.0f fps", meta.fps))
                        statTile(title: l10n.statDuration, value: formatDuration(meta.duration))
                        statTile(title: l10n.statSize, value: ByteCountFormatter.string(fromByteCount: meta.fileSize, countStyle: .file))
                    }

                    HStack(spacing: 6) {
                        Image(systemName: meta.atomReport.isLockScreenSafe ? "checkmark.seal.fill" : "wand.and.stars")
                            .foregroundStyle(meta.atomReport.isLockScreenSafe ? .green : .blue)
                        Text(meta.atomReport.isLockScreenSafe ? l10n.alreadyCompatibleNote : l10n.needsConvertNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
            } else {
                dropZone(l10n: l10n)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    private func dropZone(l10n: L10n) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "film.stack")
                .font(.system(size: 32))
                .foregroundStyle(isDropTargeted ? Color.accentColor : Color.secondary)
            Text(l10n.dropHintTitle)
                .font(.subheadline)
                .fontWeight(.medium)
            Text(l10n.dropHintSubtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
            Button(l10n.chooseFile) {
                state.pickSourceVideoPanel()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 16)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isDropTargeted ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.35),
                    style: StrokeStyle(lineWidth: 1.5, dash: [6])
                )
        )
    }

    private func statTile(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
    }

    private func encodeOptionsSection(l10n: L10n) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(l10n.encodeSettingsSection)
                .font(.headline)

            VStack(spacing: 10) {
                HStack {
                    Text(l10n.bitrateLabel)
                        .font(.subheadline)
                    Spacer()
                    Text("\(state.encodeOptions.bitrateMbps) Mbps")
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                }
                Slider(
                    value: Binding(
                        get: { Double(state.encodeOptions.bitrateMbps) },
                        set: { state.encodeOptions.bitrateMbps = Int($0.rounded()) }
                    ),
                    in: 8...30,
                    step: 2
                )
                .disabled(state.isProcessing)

                HStack {
                    Text(l10n.resolutionCapLabel)
                        .font(.subheadline)
                    Spacer()
                    Picker("", selection: $state.encodeOptions.resolutionCap) {
                        ForEach(ResolutionCap.allCases) { cap in
                            Text(l10n.resolutionCapName(cap)).tag(cap)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 150)
                    .disabled(state.isProcessing)
                }

                HStack {
                    Text(l10n.fpsCapLabel)
                        .font(.subheadline)
                    Spacer()
                    Picker("", selection: $state.encodeOptions.fpsCap) {
                        ForEach(FPSCap.allCases) { cap in
                            Text(l10n.fpsCapName(cap)).tag(cap)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 150)
                    .disabled(state.isProcessing)
                }
            }
            .padding(12)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func progressCard(l10n: L10n) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(l10n.encodingStatus)
                    .font(.caption)
                    .fontWeight(.medium)
                Spacer()
                Text("\(Int((state.progress * 100).rounded()))%")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
            }
            ProgressView(value: state.progress)
                .progressViewStyle(.linear)
            HStack {
                Spacer()
                Button(l10n.cancelButton, role: .cancel) {
                    state.cancelEncoding()
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    private func bannerCard(_ banner: StatusBanner, l10n: L10n) -> some View {
        let color: Color = {
            switch banner.kind {
            case .success: return .green
            case .error: return .red
            case .info: return .blue
            }
        }()
        let icon: String = {
            switch banner.kind {
            case .success: return "checkmark.circle.fill"
            case .error: return "exclamationmark.triangle.fill"
            case .info: return "info.circle.fill"
            }
        }()

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundStyle(color)
                Text(banner.title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
            }
            if let detail = banner.detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                if let url = banner.revealURL {
                    Button(l10n.revealInFinder) {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                    .controlSize(.small)
                }
                if banner.showOpenSettings {
                    Button(l10n.toolbarOpenSettings) {
                        WallpaperService.openWallpaperSettings()
                    }
                    .controlSize(.small)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }

    private func actionButtons(l10n: L10n) -> some View {
        VStack(spacing: 8) {
            Button {
                state.applyToSelectedSlot()
            } label: {
                HStack {
                    Image(systemName: "sparkles")
                    Text(l10n.applyToSlotButton)
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(state.sourceMetadata == nil || state.selectedSlot == nil || state.isProcessing)

            Button {
                state.exportOnlyPanel()
            } label: {
                HStack {
                    Image(systemName: "square.and.arrow.up")
                    Text(l10n.exportOnlyButton)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .disabled(state.sourceMetadata == nil || state.isProcessing)
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            let ext = url.pathExtension.lowercased()
            guard ["mp4", "mov", "m4v"].contains(ext) else { return }
            Task { @MainActor in
                state.loadSourceVideo(url: url)
            }
        }
        return true
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let m = total / 60
        let s = total % 60
        return m > 0 ? String(format: "%d:%02d", m, s) : "\(s)s"
    }
}
