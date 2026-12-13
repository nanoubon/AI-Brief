import SwiftUI
import AIBriefCore

public struct EditorialSidebarView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.animaClock) private var clock
    @Environment(\.isWindowFullScreen) private var isWindowFullScreen
    @Environment(\.animaReduceMotion) private var reduceMotion
    @Bindable var store: NewsStore

    @State private var isSourcesExpanded = true
    /// Shared by category and source rows so the selection highlight glides between both lists.
    @Namespace private var selectionNamespace

    public init(store: NewsStore) {
        self.store = store
    }

    public var body: some View {
        let sidebarShape = RoundedRectangle(cornerRadius: AnimaRadius.lg, style: .continuous)

        VStack(alignment: .leading, spacing: 0) {
            brandHeader
                .padding(.horizontal, AnimaSpacing.md)
                .padding(.top, AnimaSpacing.md)
                .padding(.bottom, AnimaSpacing.sm)

            Rectangle()
                .fill(AnimaPalette.divider(scheme))
                .frame(height: 0.75)
                .padding(.horizontal, AnimaSpacing.sm)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: AnimaSpacing.lg) {
                    VStack(alignment: .leading, spacing: AnimaSpacing.xs) {
                        sectionHeader("EDITIONS")

                        VStack(spacing: 3) {
                            ForEach(NewsCategory.allCases) { category in
                                let isSelected = store.selectedCategory == category && store.selectedSourceID == nil
                                SidebarCategoryRow(
                                    category: category,
                                    itemCount: store.count(for: category),
                                    isSelected: isSelected,
                                    selectionNamespace: selectionNamespace
                                ) {
                                    store.selectFilter(category: category, sourceID: nil)
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: AnimaSpacing.xs) {
                        Button {
                            withAnimation(AnimaMotion.resolved(AnimaMotion.fluidSpring, reduceMotion: reduceMotion)) {
                                isSourcesExpanded.toggle()
                            }
                        } label: {
                            HStack {
                                Text("PUBLICATIONS")
                                    .font(AnimaTypography.kicker)
                                    .tracking(1.4)
                                    .foregroundStyle(AnimaPalette.textMuted(scheme))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(AnimaPalette.textMuted(scheme))
                                    .rotationEffect(.degrees(isSourcesExpanded ? 90 : 0))
                                    .accessibilityHidden(true)
                            }
                            .padding(.vertical, AnimaSpacing.xxs)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(AnimaPressableButtonStyle())
                        .padding(.horizontal, AnimaSpacing.xs)
                        .accessibilityLabel("RSS Publications")
                        .accessibilityValue(isSourcesExpanded ? "Expanded" : "Collapsed")
                        .accessibilityAddTraits(.isHeader)

                        if isSourcesExpanded {
                            VStack(spacing: 3) {
                                ForEach(store.enabledSources) { source in
                                    let isSelected = store.selectedSourceID == source.id
                                    SidebarSourceRow(
                                        source: source,
                                        count: store.count(forSourceID: source.id),
                                        errorMessage: store.sourceErrors[source.id],
                                        isSelected: isSelected,
                                        selectionNamespace: selectionNamespace
                                    ) {
                                        if isSelected {
                                            store.selectFilter(category: store.selectedCategory, sourceID: nil)
                                        } else {
                                            store.selectFilter(category: .all, sourceID: source.id)
                                        }
                                    }
                                }

                                Button {
                                    store.openSettings(tab: .sources)
                                } label: {
                                    HStack(spacing: AnimaSpacing.xs) {
                                        Image(systemName: "plus.circle.fill")
                                            .font(.system(size: 13, weight: .medium))
                                            .accessibilityHidden(true)
                                        Text("Manage / Add RSS")
                                            .font(AnimaTypography.caption)
                                        Spacer()
                                    }
                                    .foregroundStyle(AnimaPalette.accentPrimary(scheme))
                                    .padding(.horizontal, AnimaSpacing.xs)
                                    .padding(.vertical, AnimaSpacing.xs)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(AnimaPressableButtonStyle())
                            }
                            .transition(.opacity.combined(with: .offset(y: -6)))
                        }
                    }
                }
                .animation(
                    AnimaMotion.resolved(AnimaMotion.snappySpring, reduceMotion: reduceMotion),
                    value: "\(store.selectedCategory.rawValue)|\(store.selectedSourceID ?? "")"
                )
                .padding(.horizontal, AnimaSpacing.xs)
                .padding(.top, AnimaSpacing.sm)
                .padding(.bottom, AnimaSpacing.md)
            }

            Rectangle()
                .fill(AnimaPalette.divider(scheme))
                .frame(height: 0.75)
                .padding(.horizontal, AnimaSpacing.sm)

            footerStatus
                .padding(.horizontal, AnimaSpacing.md)
                .padding(.vertical, AnimaSpacing.sm)
        }
        .background(AnimaPalette.sidebarSurface(scheme), in: sidebarShape)
        .overlay(
            sidebarShape
                .strokeBorder(AnimaPalette.specularBorder(scheme), lineWidth: 0.95)
                .allowsHitTesting(false)
        )
        .frame(width: 242)
        .padding(.leading, AnimaSpacing.sm)
        .padding(.trailing, AnimaSpacing.xxs)
        .padding(.top, isWindowFullScreen ? AnimaSpacing.sm : 36)
        .padding(.bottom, AnimaSpacing.sm)
    }

    private var brandHeader: some View {
        HStack(spacing: AnimaSpacing.sm) {
            AnimaAppIconMark(size: 34)

            VStack(alignment: .leading, spacing: 1) {
                Text("AI Brief")
                    .font(.system(size: 20, weight: .semibold, design: .serif))
                    .foregroundStyle(AnimaPalette.textPrimary(scheme))
                Text("Daily Digest")
                    .font(.system(size: 12, weight: .regular, design: .serif))
                    .italic()
                    .foregroundStyle(AnimaPalette.textMuted(scheme))
                    .lineLimit(1)
            }

            Spacer()
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(AnimaTypography.kicker)
            .tracking(1.4)
            .foregroundStyle(AnimaPalette.textMuted(scheme))
            .padding(.horizontal, AnimaSpacing.xs)
            .accessibilityAddTraits(.isHeader)
    }

    private var footerStatus: some View {
        HStack(spacing: AnimaSpacing.xs) {
            Circle()
                .fill(store.isSyncing ? AnimaPalette.accentGlow(scheme) : AnimaPalette.statusSuccess(scheme))
                .frame(width: 6, height: 6)
                .opacity(store.isSyncing && !reduceMotion ? 0.45 : 1)
                .animation(
                    store.isSyncing && !reduceMotion
                        ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true)
                        : (reduceMotion ? nil : .default),
                    value: store.isSyncing
                )
                .accessibilityHidden(true)

            if store.isSyncing {
                Text("Syncing \(store.completedSourceCount)/\(max(store.totalSourceCount, 1))…")
                    .font(AnimaTypography.caption)
                    .monospacedDigit()
                    .foregroundStyle(AnimaPalette.textSecondary(scheme))
            } else if let last = store.lastSyncedAt {
                Text("Updated \(RelativeTimestampText.format(last, relativeTo: clock.now))")
                    .font(AnimaTypography.caption)
                    .foregroundStyle(AnimaPalette.textMuted(scheme))
                    .lineLimit(1)
            } else {
                Text("\(store.enabledSources.count) RSS feeds")
                    .font(AnimaTypography.caption)
                    .foregroundStyle(AnimaPalette.textMuted(scheme))
            }

            Spacer()

            Button {
                store.openSettings(tab: .appearance)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AnimaPalette.textSecondary(scheme))
            }
            .buttonStyle(AnimaIconButtonStyle(size: 30))
            .accessibilityLabel("Open Settings")
            .help("Settings (⌘,)")
        }
    }
}

private struct SidebarCategoryRow: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.animaReduceMotion) private var reduceMotion
    @State private var isHovered = false
    let category: NewsCategory
    let itemCount: Int
    let isSelected: Bool
    let selectionNamespace: Namespace.ID
    let action: () -> Void

    var body: some View {
        let rowShape = RoundedRectangle(cornerRadius: AnimaRadius.sm, style: .continuous)
        let accent = category.accentTextColor(for: scheme)

        Button(action: action) {
            HStack(spacing: 9) {
                Color.clear
                    .frame(width: 3, height: 16)
                    .accessibilityHidden(true)

                Image(systemName: category.symbolName)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? accent : AnimaPalette.textSecondary(scheme))
                    .frame(width: 18)
                    .accessibilityHidden(true)

                Text(category.displayName)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? AnimaPalette.textPrimary(scheme) : AnimaPalette.textSecondary(scheme))
                    .lineLimit(1)

                Spacer()

                if itemCount > 0 {
                    Text("\(itemCount)")
                        .font(AnimaTypography.meta)
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? AnimaPalette.textPrimary(scheme) : AnimaPalette.textMuted(scheme))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(isSelected ? category.accentColor.opacity(0.24) : AnimaPalette.skeletonBase(scheme))
                        )
                }
            }
            .padding(.leading, 4)
            .padding(.trailing, AnimaSpacing.xs)
            .padding(.vertical, 7)
            .background {
                SidebarSelectionBackground(
                    isSelected: isSelected,
                    isHovered: isHovered,
                    tint: category.accentColor,
                    barColor: accent,
                    shape: rowShape,
                    namespace: selectionNamespace
                )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(AnimaPressableButtonStyle(pressScale: 0.985))
        .animaHover($isHovered, reduceMotion: reduceMotion)
        .accessibilityLabel(category.displayName)
        .accessibilityValue(itemCount > 0 ? "\(itemCount) stories" : "No stories")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct SidebarSourceRow: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.animaReduceMotion) private var reduceMotion
    @State private var isHovered = false
    let source: NewsSource
    let count: Int
    let errorMessage: String?
    let isSelected: Bool
    let selectionNamespace: Namespace.ID
    let action: () -> Void

    var body: some View {
        let rowShape = RoundedRectangle(cornerRadius: AnimaRadius.sm, style: .continuous)
        let brandColor = Color(hex: source.brandHex)

        Button(action: action) {
            HStack(spacing: 8) {
                Color.clear
                    .frame(width: 3, height: 14)
                    .accessibilityHidden(true)

                PublisherMonogramBadge(
                    sourceName: source.name,
                    brandHex: source.brandHex,
                    size: 19
                )

                Text(source.name)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? AnimaPalette.textPrimary(scheme) : AnimaPalette.textSecondary(scheme))
                    .lineLimit(1)

                Spacer()

                if let errorMessage {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(AnimaPalette.statusWarning(scheme))
                        .help(errorMessage)
                        .accessibilityLabel("Feed error: \(errorMessage)")
                } else if count > 0 {
                    Text("\(count)")
                        .font(AnimaTypography.meta)
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? AnimaPalette.textPrimary(scheme) : AnimaPalette.textMuted(scheme))
                }
            }
            .padding(.leading, 4)
            .padding(.trailing, AnimaSpacing.xs)
            .padding(.vertical, 6)
            .background {
                SidebarSelectionBackground(
                    isSelected: isSelected,
                    isHovered: isHovered,
                    tint: brandColor,
                    barColor: brandColor,
                    shape: rowShape,
                    namespace: selectionNamespace
                )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(AnimaPressableButtonStyle(pressScale: 0.985))
        .animaHover($isHovered, reduceMotion: reduceMotion)
        .accessibilityLabel(source.name)
        .accessibilityValue("\(count) stories")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Hover wash plus the selected pill; the pill uses matched geometry so it slides to whichever row is selected.
private struct SidebarSelectionBackground: View {
    @Environment(\.colorScheme) private var scheme
    let isSelected: Bool
    let isHovered: Bool
    let tint: Color
    let barColor: Color
    let shape: RoundedRectangle
    let namespace: Namespace.ID

    var body: some View {
        ZStack(alignment: .leading) {
            shape
                .fill(AnimaPalette.hoverOverlay(scheme))
                .opacity(isHovered && !isSelected ? 1 : 0)

            if isSelected {
                ZStack(alignment: .leading) {
                    shape.fill(tint.opacity(scheme == .dark ? 0.17 : 0.11))
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(barColor)
                        .frame(width: 3, height: 16)
                        .padding(.leading, 4)
                }
                .matchedGeometryEffect(id: "sidebarSelection", in: namespace)
            }
        }
    }
}
