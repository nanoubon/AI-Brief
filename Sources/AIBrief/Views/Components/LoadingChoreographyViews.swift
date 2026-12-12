import SwiftUI
import AIBriefCore

// MARK: - Cold-Start Launch Overlay (Static, Zero Animations)

public struct LaunchAuroraView: View {
    @Environment(\.colorScheme) private var scheme
    let completedCount: Int
    let totalCount: Int
    let activeSourceName: String
    let reduceMotion: Bool

    public init(
        completedCount: Int,
        totalCount: Int,
        activeSourceName: String,
        reduceMotion: Bool = true
    ) {
        self.completedCount = completedCount
        self.totalCount = totalCount
        self.activeSourceName = activeSourceName
        self.reduceMotion = reduceMotion
    }

    public var body: some View {
        let progress = totalCount > 0 ? Double(completedCount) / Double(totalCount) : 0.15

        VStack(spacing: 20) {
            AnimaAppIconMark(size: 62)

            VStack(spacing: 8) {
                Text("AI Brief")
                    .font(AnimaTypography.mastheadTitle)
                    .foregroundStyle(AnimaPalette.textPrimary(scheme))

                HStack(spacing: 5) {
                    Text("Gathering today’s stories")
                    Text("\(completedCount)/\(max(totalCount, 1))")
                        .monospacedDigit()
                        .foregroundStyle(AnimaPalette.accentPrimary(scheme))
                }
                .font(AnimaTypography.meta)
                .foregroundStyle(AnimaPalette.textSecondary(scheme))

                if !activeSourceName.isEmpty {
                    Text(activeSourceName)
                        .font(AnimaTypography.caption)
                        .foregroundStyle(AnimaPalette.textMuted(scheme))
                }
            }

            ProgressView(value: progress)
                .tint(AnimaPalette.accentPrimary(scheme))
                .frame(width: 210)
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 34)
        .animaGlassSurface(cornerRadius: AnimaRadius.lg)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Loading AI Brief, syncing \(completedCount) of \(max(totalCount, 1)) RSS feeds")
    }
}

// MARK: - Static Editorial Skeleton Grid (Zero Shimmer)

public struct EditorialSkeletonGrid: View {
    @Environment(\.colorScheme) private var scheme
    let layoutMode: FeedLayoutMode
    let reduceMotion: Bool

    public init(layoutMode: FeedLayoutMode, reduceMotion: Bool = true) {
        self.layoutMode = layoutMode
        self.reduceMotion = reduceMotion
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: AnimaSpacing.xl) {
            if layoutMode == .magazine {
                RoundedRectangle(cornerRadius: AnimaRadius.lg)
                    .fill(AnimaPalette.skeletonBase(scheme))
                    .frame(height: 360)
                    .animaCardSurface(cornerRadius: AnimaRadius.lg)

                HStack(spacing: 18) {
                    ForEach(0..<2, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: AnimaRadius.lg)
                            .fill(AnimaPalette.skeletonBase(scheme))
                            .frame(height: 232)
                            .animaCardSurface(cornerRadius: AnimaRadius.lg)
                    }
                }

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 285, maximum: 440), spacing: AnimaSpacing.lg)],
                    spacing: AnimaSpacing.lg
                ) {
                    ForEach(0..<6, id: \.self) { _ in
                        cardSkeleton
                    }
                }
            } else {
                LazyVStack(spacing: AnimaSpacing.sm) {
                    ForEach(0..<8, id: \.self) { _ in
                        listSkeleton
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var cardSkeleton: some View {
        VStack(alignment: .leading, spacing: 12) {
            RoundedRectangle(cornerRadius: AnimaRadius.sm)
                .fill(AnimaPalette.skeletonBase(scheme))
                .frame(height: 164)

            VStack(alignment: .leading, spacing: AnimaSpacing.xs) {
                skeletonPill(width: 240, height: 18)
                skeletonPill(width: 190, height: 18)
                skeletonPill(width: 220, height: 12)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, AnimaSpacing.xxs)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 356, maxHeight: 356, alignment: .topLeading)
        .animaCardSurface(cornerRadius: AnimaRadius.md)
    }

    private var listSkeleton: some View {
        HStack(spacing: AnimaSpacing.md) {
            RoundedRectangle(cornerRadius: AnimaRadius.sm)
                .fill(AnimaPalette.skeletonBase(scheme))
                .frame(width: 124, height: 86)

            VStack(alignment: .leading, spacing: 6) {
                skeletonPill(width: 140, height: 14)
                skeletonPill(width: 360, height: 18)
                skeletonPill(width: 260, height: 13)
            }
            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 114, maxHeight: 114, alignment: .leading)
        .animaCardSurface(cornerRadius: AnimaRadius.md)
    }

    private func skeletonPill(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: height / 2)
            .fill(AnimaPalette.skeletonBase(scheme))
            .frame(maxWidth: width, minHeight: height, maxHeight: height)
    }
}

// MARK: - Bottom-Anchored Sync Pill (Flat Opaque, Zero Animations)

public struct FloatingSyncPill: View {
    @Environment(\.colorScheme) private var scheme

    let isSyncing: Bool
    let completedCount: Int
    let totalCount: Int
    let activeSourceName: String
    let newStoriesCount: Int?
    let isTranslatingFeed: Bool
    let translationCompleted: Int
    let translationTotal: Int
    let targetLanguageBadge: String
    let reduceMotion: Bool

    public init(
        isSyncing: Bool,
        completedCount: Int,
        totalCount: Int,
        activeSourceName: String,
        newStoriesCount: Int?,
        isTranslatingFeed: Bool = false,
        translationCompleted: Int = 0,
        translationTotal: Int = 0,
        targetLanguageBadge: String = "TH",
        reduceMotion: Bool = true
    ) {
        self.isSyncing = isSyncing
        self.completedCount = completedCount
        self.totalCount = totalCount
        self.activeSourceName = activeSourceName
        self.newStoriesCount = newStoriesCount
        self.isTranslatingFeed = isTranslatingFeed
        self.translationCompleted = translationCompleted
        self.translationTotal = translationTotal
        self.targetLanguageBadge = targetLanguageBadge
        self.reduceMotion = reduceMotion
    }

    public var body: some View {
        let syncProgress = totalCount > 0 ? Double(completedCount) / Double(totalCount) : 0
        let transProgress = translationTotal > 0 ? Double(translationCompleted) / Double(translationTotal) : 0

        Group {
            if isSyncing || newStoriesCount != nil || isTranslatingFeed {
                HStack(spacing: 10) {
                    if isSyncing {
                        Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AnimaPalette.accentPrimary(scheme))
                            .accessibilityHidden(true)

                        HStack(spacing: 5) {
                            Text("Syncing")
                                .foregroundStyle(AnimaPalette.textSecondary(scheme))
                            Text("\(completedCount)/\(max(totalCount, 1))")
                                .monospacedDigit()
                                .foregroundStyle(AnimaPalette.textPrimary(scheme))
                        }
                        .font(AnimaTypography.meta)

                        if !activeSourceName.isEmpty {
                            Text("· \(activeSourceName)")
                                .font(AnimaTypography.caption)
                                .foregroundStyle(AnimaPalette.textMuted(scheme))
                                .lineLimit(1)
                                .frame(maxWidth: 140, alignment: .leading)
                        }

                        progressBar(progress: syncProgress)
                    } else if isTranslatingFeed {
                        Image(systemName: "character.bubble")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AnimaPalette.accentGlow(scheme))
                            .accessibilityHidden(true)

                        HStack(spacing: 5) {
                            Text("Translating to \(targetLanguageBadge)")
                                .foregroundStyle(AnimaPalette.textSecondary(scheme))
                            Text("\(translationCompleted)/\(max(translationTotal, 1))")
                                .monospacedDigit()
                                .foregroundStyle(AnimaPalette.textPrimary(scheme))
                        }
                        .font(AnimaTypography.meta)

                        progressBar(progress: transProgress)
                    } else if let count = newStoriesCount {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AnimaPalette.statusSuccess(scheme))
                            .accessibilityHidden(true)
                        Text(count == 1 ? "1 new story" : "\(count) new stories")
                            .font(AnimaTypography.meta)
                            .foregroundStyle(AnimaPalette.textPrimary(scheme))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, AnimaSpacing.xs)
                .animaGlassSurface(cornerRadius: AnimaRadius.pill)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(accessibilityStatusText)
            }
        }
        .onChange(of: newStoriesCount) { _, newValue in
            if newValue != nil {
                AccessibilityNotification.Announcement(accessibilityStatusText).post()
            }
        }
    }

    private func progressBar(progress: Double) -> some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(AnimaPalette.skeletonBase(scheme))
                .frame(width: 58, height: 4)
            Capsule()
                .fill(AnimaPalette.accentPrimary(scheme))
                .frame(width: max(6, 58 * progress), height: 4)
        }
    }

    private var accessibilityStatusText: String {
        if isSyncing {
            return "Syncing \(completedCount) of \(max(totalCount, 1)) RSS feeds"
        }
        if isTranslatingFeed {
            return "Translating offline to \(targetLanguageBadge), \(translationCompleted) of \(max(translationTotal, 1)) cards"
        }
        return "\(newStoriesCount ?? 0) new stories loaded"
    }
}

// MARK: - Reader Prose Loading Skeleton

public struct ReaderSkeletonView: View {
    @Environment(\.colorScheme) private var scheme
    let reduceMotion: Bool

    public init(reduceMotion: Bool = true) {
        self.reduceMotion = reduceMotion
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(0..<4, id: \.self) { group in
                VStack(alignment: .leading, spacing: 9) {
                    if group == 1 {
                        line(width: 240, height: 18)
                            .padding(.top, 8)
                    }
                    line(width: 620, height: 13)
                    line(width: 590, height: 13)
                    line(width: 610, height: 13)
                    line(width: 410, height: 13)
                }
            }
        }
        .padding(.top, 12)
        .accessibilityHidden(true)
    }

    private func line(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: height / 2)
            .fill(AnimaPalette.skeletonBase(scheme))
            .frame(maxWidth: width, minHeight: height, maxHeight: height)
    }
}
