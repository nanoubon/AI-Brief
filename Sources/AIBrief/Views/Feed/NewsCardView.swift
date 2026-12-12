import SwiftUI
import AppKit
import AIBriefCore

public struct NewsCardView: View {
    @Environment(\.colorScheme) private var scheme

    let article: NewsArticle
    let brandHex: String
    let index: Int
    let translatedTitle: String?
    let translatedSummary: String?
    let isBookmarked: Bool
    let isRead: Bool
    let isSelected: Bool
    let shouldAnimateEntrance: Bool
    let reduceMotion: Bool
    let onOpen: () -> Void
    let onToggleBookmark: () -> Void
    let onToggleRead: (() -> Void)?

    public init(
        article: NewsArticle,
        brandHex: String,
        index: Int,
        translatedTitle: String? = nil,
        translatedSummary: String? = nil,
        isBookmarked: Bool,
        isRead: Bool,
        isSelected: Bool,
        shouldAnimateEntrance: Bool = false,
        reduceMotion: Bool = true,
        onOpen: @escaping () -> Void,
        onToggleBookmark: @escaping () -> Void,
        onToggleRead: (() -> Void)? = nil
    ) {
        self.article = article
        self.brandHex = brandHex
        self.index = index
        self.translatedTitle = translatedTitle
        self.translatedSummary = translatedSummary
        self.isBookmarked = isBookmarked
        self.isRead = isRead
        self.isSelected = isSelected
        self.shouldAnimateEntrance = shouldAnimateEntrance
        self.reduceMotion = reduceMotion
        self.onOpen = onOpen
        self.onToggleBookmark = onToggleBookmark
        self.onToggleRead = onToggleRead
    }

    public var body: some View {
        let displayTitle = translatedTitle ?? article.title
        let cardShape = RoundedRectangle(cornerRadius: AnimaRadius.md, style: .continuous)
        let categoryAccent = article.category.accentTextColor(for: scheme)

        ZStack(alignment: .topTrailing) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 0) {
                    // Edge-to-edge editorial cover image
                    ZStack(alignment: .bottomLeading) {
                        ArticleThumbnailView(
                            article: article,
                            brandHex: brandHex,
                            maxPixelSize: 480
                        )
                        .frame(height: 162)

                        LinearGradient(
                            colors: [Color.clear, Color.black.opacity(0.42)],
                            startPoint: .center,
                            endPoint: .bottom
                        )
                        .frame(height: 162)

                        HStack(spacing: 6) {
                            PublisherMonogramBadge(
                                sourceName: article.sourceName,
                                brandHex: brandHex,
                                size: 17
                            )
                            Text(article.sourceName)
                                .font(AnimaTypography.badge)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                        .padding(.leading, 5)
                        .padding(.trailing, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.black.opacity(0.74)))
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
                        )
                        .padding(12)
                    }
                    .frame(height: 162)

                    Rectangle()
                        .fill(AnimaPalette.divider(scheme))
                        .frame(height: 0.75)

                    // Editorial typography & metadata body
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            HStack(spacing: 4) {
                                Image(systemName: article.category.symbolName)
                                    .font(.system(size: 9.5, weight: .bold))
                                    .accessibilityHidden(true)
                                Text(article.category.shortName.uppercased())
                                    .font(AnimaTypography.badge)
                                    .tracking(0.4)
                            }
                            .foregroundStyle(categoryAccent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(
                                Capsule()
                                    .fill(article.category.accentColor.opacity(scheme == .dark ? 0.14 : 0.10))
                            )
                            .lineLimit(1)

                            Spacer()

                            RelativeTimestampText(date: article.publishedAt)
                                .font(AnimaTypography.meta)
                                .foregroundStyle(AnimaPalette.textMuted(scheme))
                                .lineLimit(1)
                        }

                        Text(displayTitle)
                            .font(AnimaTypography.cardTitle)
                            .foregroundStyle(isRead ? AnimaPalette.textSecondary(scheme) : AnimaPalette.textPrimary(scheme))
                            .lineSpacing(2.5)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)

                        let displaySummary = translatedSummary ?? article.summary
                        if !displaySummary.isEmpty {
                            Text(displaySummary)
                                .font(AnimaTypography.body)
                                .foregroundStyle(AnimaPalette.textSecondary(scheme))
                                .lineSpacing(1.5)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }

                        Spacer(minLength: 0)

                        Rectangle()
                            .fill(AnimaPalette.divider(scheme))
                            .frame(height: 0.75)

                        HStack(spacing: AnimaSpacing.xs) {
                            Label("\(article.estimatedReadMinutes) min read", systemImage: "book")
                                .font(AnimaTypography.meta)
                                .foregroundStyle(AnimaPalette.textMuted(scheme))

                            Spacer()

                            HStack(spacing: 4) {
                                Text("Read")
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 10, weight: .bold))
                                    .accessibilityHidden(true)
                            }
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(isSelected ? AnimaPalette.accentPrimary(scheme) : AnimaPalette.textSecondary(scheme))
                        }
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 13)
                }
                .frame(maxWidth: .infinity, minHeight: 360, maxHeight: 360, alignment: .topLeading)
                .contentShape(cardShape)
            }
            .buttonStyle(AnimaPressableButtonStyle())
            .accessibilityLabel("\(isRead ? "" : "Unread. ")\(article.sourceName): \(displayTitle)")

            HStack(spacing: 6) {
                if !isRead {
                    Circle()
                        .fill(AnimaPalette.accentPrimary(scheme))
                        .frame(width: 7.5, height: 7.5)
                        .padding(6)
                        .background(Circle().fill(Color.black.opacity(0.68)))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6))
                        .help("Unread story")
                        .accessibilityHidden(true)
                }

                Button(action: onToggleBookmark) {
                    Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isBookmarked ? AnimaPalette.bookmarkActiveOnPhoto : .white)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.black.opacity(0.68)))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6))
                }
                .buttonStyle(AnimaIconButtonStyle(size: 30))
                .accessibilityLabel(isBookmarked ? "Remove bookmark" : "Bookmark article")
                .accessibilityHint(displayTitle)
                .help(isBookmarked ? "Remove Bookmark" : "Save for Later")
            }
            .padding(12)
        }
        .clipShape(cardShape)
        .animaCardSurface(cornerRadius: AnimaRadius.md, isSelected: isSelected)
        .animaArticleContextMenu(
            article: article,
            isBookmarked: isBookmarked,
            isRead: isRead,
            onOpen: onOpen,
            onToggleBookmark: onToggleBookmark,
            onToggleRead: onToggleRead
        )
    }
}

// MARK: - Compact Editorial List Row

public struct NewsListRowView: View {
    @Environment(\.colorScheme) private var scheme

    let article: NewsArticle
    let brandHex: String
    let index: Int
    let translatedTitle: String?
    let translatedSummary: String?
    let isBookmarked: Bool
    let isRead: Bool
    let isSelected: Bool
    let shouldAnimateEntrance: Bool
    let reduceMotion: Bool
    let onOpen: () -> Void
    let onToggleBookmark: () -> Void
    let onToggleRead: (() -> Void)?

    public init(
        article: NewsArticle,
        brandHex: String,
        index: Int,
        translatedTitle: String? = nil,
        translatedSummary: String? = nil,
        isBookmarked: Bool,
        isRead: Bool,
        isSelected: Bool,
        shouldAnimateEntrance: Bool = false,
        reduceMotion: Bool = true,
        onOpen: @escaping () -> Void,
        onToggleBookmark: @escaping () -> Void,
        onToggleRead: (() -> Void)? = nil
    ) {
        self.article = article
        self.brandHex = brandHex
        self.index = index
        self.translatedTitle = translatedTitle
        self.translatedSummary = translatedSummary
        self.isBookmarked = isBookmarked
        self.isRead = isRead
        self.isSelected = isSelected
        self.shouldAnimateEntrance = shouldAnimateEntrance
        self.reduceMotion = reduceMotion
        self.onOpen = onOpen
        self.onToggleBookmark = onToggleBookmark
        self.onToggleRead = onToggleRead
    }

    public var body: some View {
        let displayTitle = translatedTitle ?? article.title
        let rowShape = RoundedRectangle(cornerRadius: AnimaRadius.md, style: .continuous)
        let thumbShape = RoundedRectangle(cornerRadius: AnimaRadius.sm, style: .continuous)

        ZStack(alignment: .trailing) {
            Button(action: onOpen) {
                HStack(spacing: AnimaSpacing.md) {
                    ArticleThumbnailView(
                        article: article,
                        brandHex: brandHex,
                        maxPixelSize: 260
                    )
                    .frame(width: 128, height: 88)
                    .clipShape(thumbShape)
                    .overlay(
                        thumbShape
                            .strokeBorder(AnimaPalette.divider(scheme), lineWidth: 0.75)
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 7) {
                            if !isRead {
                                Circle()
                                    .fill(AnimaPalette.accentPrimary(scheme))
                                    .frame(width: 6.5, height: 6.5)
                                    .help("Unread story")
                                    .accessibilityHidden(true)
                            }

                            PublisherMonogramBadge(
                                sourceName: article.sourceName,
                                brandHex: brandHex,
                                size: 17
                            )

                            Text(article.sourceName)
                                .font(AnimaTypography.badge)
                                .foregroundStyle(AnimaPalette.textSecondary(scheme))
                                .lineLimit(1)

                            Text("·")
                                .foregroundStyle(AnimaPalette.textMuted(scheme))

                            Text(article.category.shortName.uppercased())
                                .font(AnimaTypography.badge)
                                .foregroundStyle(article.category.accentTextColor(for: scheme))
                                .lineLimit(1)

                            Text("·")
                                .foregroundStyle(AnimaPalette.textMuted(scheme))

                            RelativeTimestampText(date: article.publishedAt)
                                .font(AnimaTypography.meta)
                                .foregroundStyle(AnimaPalette.textMuted(scheme))
                                .lineLimit(1)

                            Text("·")
                                .foregroundStyle(AnimaPalette.textMuted(scheme))

                            Text("\(article.estimatedReadMinutes) min")
                                .font(AnimaTypography.meta)
                                .foregroundStyle(AnimaPalette.textMuted(scheme))

                            Spacer()
                        }

                        Text(displayTitle)
                            .font(AnimaTypography.listTitle)
                            .foregroundStyle(isRead ? AnimaPalette.textSecondary(scheme) : AnimaPalette.textPrimary(scheme))
                            .lineSpacing(2)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        let displaySummary = translatedSummary ?? article.summary
                        if !displaySummary.isEmpty {
                            Text(displaySummary)
                                .font(AnimaTypography.caption)
                                .foregroundStyle(AnimaPalette.textSecondary(scheme))
                                .lineLimit(1)
                        }
                    }
                    .padding(.trailing, 44)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, minHeight: 116, maxHeight: 116, alignment: .leading)
                .contentShape(rowShape)
            }
            .buttonStyle(AnimaPressableButtonStyle())
            .accessibilityLabel("\(isRead ? "" : "Unread. ")\(article.sourceName): \(displayTitle)")

            Button(action: onToggleBookmark) {
                Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isBookmarked ? AnimaPalette.statusWarning(scheme) : AnimaPalette.textMuted(scheme))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(AnimaPalette.skeletonBase(scheme)))
            }
            .buttonStyle(AnimaIconButtonStyle(size: 32))
            .padding(.trailing, 14)
            .accessibilityLabel(isBookmarked ? "Remove bookmark" : "Bookmark article")
            .accessibilityHint(displayTitle)
            .help(isBookmarked ? "Remove Bookmark" : "Save for Later")
        }
        .animaCardSurface(cornerRadius: AnimaRadius.md, isSelected: isSelected)
        .animaArticleContextMenu(
            article: article,
            isBookmarked: isBookmarked,
            isRead: isRead,
            onOpen: onOpen,
            onToggleBookmark: onToggleBookmark,
            onToggleRead: onToggleRead
        )
    }
}
