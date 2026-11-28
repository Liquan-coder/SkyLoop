import SkyLoopCore
import SwiftUI

struct SlotGridView: View {
    @EnvironmentObject var state: AppState

    private let columns = [
        GridItem(.adaptive(minimum: 168, maximum: 220), spacing: 14)
    ]

    var body: some View {
        let l10n = state.l10n
        VStack(spacing: 0) {
            // 分類頁籤與搜尋列
            VStack(spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(AerialCategory.allCases) { cat in
                        categoryPill(
                            title: l10n.categoryName(cat),
                            isSelected: state.selectedTab == .category(cat)
                        ) {
                            state.selectedTab = .category(cat)
                        }
                    }

                    categoryPill(
                        title: "\(l10n.customFilter) (\(state.customSlotsCount))",
                        isSelected: state.selectedTab == .custom,
                        accent: true
                    ) {
                        state.selectedTab = .custom
                    }

                    Spacer()

                    Text("\(state.filteredSlots.count) \(l10n.slotCountSuffix)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField(l10n.searchPlaceholder, text: $state.searchText)
                        .textFieldStyle(.plain)
                    if !state.searchText.isEmpty {
                        Button {
                            state.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            }
            .padding(14)

            Divider()

            // 空拍縮圖卡片網格
            if state.filteredSlots.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: state.selectedTab == .custom ? "sparkles.rectangle.stack" : "magnifyingglass")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)
                    Text(state.selectedTab == .custom ? l10n.emptyCustomList : l10n.emptySearchList)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(state.filteredSlots) { slot in
                            SlotCardView(
                                slot: slot,
                                thumbnail: state.thumbnailImage(for: slot.thumbnailURL),
                                isSelected: state.selectedSlotID == slot.id,
                                l10n: l10n
                            )
                            .onTapGesture {
                                state.selectedSlotID = slot.id
                            }
                        }
                    }
                    .padding(16)
                }
            }
        }
    }

    private func categoryPill(
        title: String,
        isSelected: Bool,
        accent: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    isSelected
                        ? (accent ? Color.purple.opacity(0.85) : Color.accentColor)
                        : Color.secondary.opacity(0.14),
                    in: Capsule()
                )
                .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}

private struct SlotCardView: View {
    let slot: AerialSlot
    let thumbnail: NSImage?
    let isSelected: Bool
    let l10n: L10n

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let thumbnail {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .aspectRatio(16 / 10, contentMode: .fill)
                    } else {
                        Rectangle()
                            .fill(Color.secondary.opacity(0.2))
                            .aspectRatio(16 / 10, contentMode: .fit)
                            .overlay(
                                Image(systemName: "film")
                                    .font(.title2)
                                    .foregroundStyle(.secondary)
                            )
                    }
                }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 3 : 1)
                )

                // 狀態標籤
                statusBadge
                    .padding(6)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(slot.localizedName)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                if let rec = slot.customRecord {
                    Text(rec.sourceFileName)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.purple)
                        .lineLimit(1)
                } else {
                    Text(slot.englishName)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var statusBadge: some View {
        if slot.isCustomized {
            Text(l10n.badgeCustom)
                .font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.purple.opacity(0.9), in: Capsule())
                .foregroundStyle(.white)
        } else if slot.isDownloaded {
            Text(l10n.badgeDownloaded)
                .font(.system(size: 10, weight: .medium))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.black.opacity(0.6), in: Capsule())
                .foregroundStyle(.white)
        }
    }
}
