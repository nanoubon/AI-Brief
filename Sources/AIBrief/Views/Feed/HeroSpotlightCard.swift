import SwiftUI
import AppKit
import AIBriefCore

// MARK: - Fast Zero-ICU Relative Timestamp Text

struct RelativeTimestampText: View {
    @Environment(\.animaClock) private var clock
    let date: Date

    static func format(_ date: Date, relativeTo now: Date) -> String {
        let elapsed = Int(now.timeIntervalSince(date))
        if elapsed < 60 { return "Just now" }
        let minutes = elapsed / 60
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h ago" }
        let days = hours / 24
        if days == 1 { return "Yesterday" }
        if days < 7 { return "\(days)d ago" }
        let weeks = days / 7
        if weeks < 5 { return "\(weeks)w ago" }
        let months = days / 30
        if months < 12 { return "\(months)mo ago" }
        let years = max(1, days / 365)
        return "\(years)y ago"
    }

    var body: some View {
        Text(Self.format(date, relativeTo: clock.now))
    }
}

// MARK: - Shared Article Context Menu

struct ArticleContextMenuModifier: ViewModifier {
    let article: NewsArticle
    let isBookmarked: Bool?
    let isRead: Bool?
    let onOpen: () -> Void
    let onToggleBookmark: (() -> Void)?
    let onToggleRead: (() -> Void)?

    func body(content: Content) -> some View {
        content.contextMenu {
            Button {
                onOpen()
            } label: {
                Label("Open Story", systemImage: "doc.plaintext")
            }
            Button {
                NSWorkspace.shared.open(article.link)
            } label: {
                Label("Open in Default Browser", systemImage: "safari")
            }
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(article.link.absoluteString, forType: .string)
            } label: {
                Label("Copy Link", systemImage: "link")
            }
            if onToggleBookmark != nil || onToggleRead != nil {
                Divider()
            }
            if let onToggleBookmark, let isBookmarked {
                Button {
                    onToggleBookmark()
                } label: {
                    Label(
                        isBookmarked ? "Remove Bookmark" : "Bookmark Story",
                        systemImage: isBookmarked ? "bookmark.slash" : "bookmark"
                    )
                }
            }
            if let onToggleRead, let isRead {
                Button {
                    onToggleRead()
                } label: {
                    Label(
                        isRead ? "Mark as Unread" : "Mark as Read",
                        systemImage: isRead ? "envelope.badge" : "checkmark.circle"
                    )
                }
            }
        }
    }
}

extension View {
    func animaArticleContextMenu(
        article: NewsArticle,
        isBookmarked: Bool? = nil,
        isRead: Bool? = nil,
        onOpen: @escaping () -> Void,
        onToggleBookmark: (() -> Void)? = nil,
        onToggleRead: (() -> Void)? = nil
    ) -> some View {
        modifier(
            ArticleContextMenuModifier(
                article: article,
                isBookmarked: isBookmarked,
                isRead: isRead,
                onOpen: onOpen,
                onToggleBookmark: onToggleBookmark,
                onToggleRead: onToggleRead
            )
        )
    }
}

// MARK: - Lead Hero Spotlight (Story #1)

public struct HeroSpotlightCard: View {
    @Environment(\.colorScheme) private var scheme

    let article: NewsArticle
    let brandHex: String
    let translatedTitle: String?
    let translatedSummary: String?
    let isBookmarked: Bool
    let isSelected: Bool
    let reduceMotion: Bool
    let onOpen: () -> Void
    let onToggleBookmark: () -> Void

    public init(
        article: NewsArticle,
        brandHex: String,
        translatedTitle: String? = nil,
        translatedSummary: String? = nil,
        isBookmarked: Bool,
        isSelected: Bool,
        reduceMotion: Bool = true,
        onOpen: @escaping () -> Void,
        onToggleBookmark: @escaping () -> Void
    ) {
        self.article = article
        self.brandHex = brandHex
        self.translatedTitle = translatedTitle
        self.translatedSummary = translatedSummary
        self.isBookmarked = isBookmarked
        self.isSelected = isSelected
        self.reduceMotion = reduceMotion
        self.onOpen = onOpen
        self.onToggleBookmark = onToggleBookmark
    }

    public var body: some View {
        let displayTitle = translatedTitle ?? article.title
        let shape = RoundedRectangle(cornerRadius: AnimaRadius.lg, style: .continuous)

        ZStack(alignment: .topTrailing) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        HStack(spacing: AnimaSpacing.xs) {
                            PublisherMonogramBadge(
                                sourceName: article.sourceName,
                                brandHex: brandHex,
                                size: 20
                            )
                            Text(article.sourceName)
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.leading, 6)
                        .padding(.trailing, AnimaSpacing.sm)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
                        )

                        Spacer()
                    }
                    .padding(.trailing, 48)

                    Spacer(minLength: 48)

                    VStack(alignment: .leading, spacing: 10) {
                        Text(displayTitle)
                            .font(AnimaTypography.heroTitle)
                            .foregroundStyle(.white)
                            .lineSpacing(2.5)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)

                        let displaySummary = translatedSummary ?? article.summary
                        if !displaySummary.isEmpty {
                            Text(displaySummary)
                                .font(AnimaTypography.body)
                                .foregroundStyle(Color.white.opacity(0.86))
                                .lineSpacing(2.5)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: 740, alignment: .leading)
                        }
                    }

                    HStack(spacing: 14) {
                        Label {
                            RelativeTimestampText(date: article.publishedAt)
                        } icon: {
                            Image(systemName: "clock")
                        }
                        Label("\(article.estimatedReadMinutes) min read", systemImage: "book")
                        if let author = article.author {
                            Label(author, systemImage: "person")
                                .lineLimit(1)
                        }

                        Spacer()

                        HStack(spacing: 6) {
                            Text("Read story")
                            Image(systemName: "arrow.right")
                                .font(.system(size: 11, weight: .bold))
                                .accessibilityHidden(true)
                        }
                        .font(.system(.callout, weight: .semibold))
                        .foregroundStyle(AnimaPalette.heroCtaInk)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.white))
                    }
                    .font(AnimaTypography.meta)
                    .foregroundStyle(Color.white.opacity(0.86))
                    .padding(.top, 2)
                }
                .padding(28)
                .frame(maxWidth: .infinity, minHeight: 360, maxHeight: 360, alignment: .bottomLeading)
                .background {
                    ZStack {
                        ArticleThumbnailView(
                            article: article,
                            brandHex: brandHex,
                            maxPixelSize: 800
                        )

                        LinearGradient(
                            stops: [
                                .init(color: Color.black.opacity(0.10), location: 0.0),
                                .init(color: Color.black.opacity(0.42), location: 0.48),
                                .init(color: Color(hex: "#0A0908").opacity(0.9), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                }
                .contentShape(shape)
            }
            .buttonStyle(AnimaPressableButtonStyle())
            .accessibilityLabel("\(article.sourceName): \(displayTitle)")

            Button(action: onToggleBookmark) {
                Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isBookmarked ? AnimaPalette.bookmarkActiveOnPhoto : .white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.black.opacity(0.72)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7))
            }
            .buttonStyle(AnimaIconButtonStyle(size: 36))
            .padding(AnimaSpacing.xl)
            .accessibilityLabel(isBookmarked ? "Remove bookmark" : "Bookmark lead story")
            .accessibilityHint(displayTitle)
            .help(isBookmarked ? "Remove Bookmark" : "Save for Later")
        }
        .clipShape(shape)
        .overlay {
            if isSelected {
                shape
                    .strokeBorder(AnimaPalette.accentPrimary(scheme), lineWidth: 1.5)
                    .allowsHitTesting(false)
            } else {
                shape
                    .strokeBorder(AnimaPalette.specularBorder(scheme), lineWidth: 1.0)
                    .allowsHitTesting(false)
            }
        }
        .animaArticleContextMenu(
            article: article,
            isBookmarked: isBookmarked,
            onOpen: onOpen,
            onToggleBookmark: onToggleBookmark
        )
    }
}

// MARK: - Bento Secondary Feature Card (Stories #2 & #3)

public struct BentoSecondaryCard: View {
    @Environment(\.colorScheme) private var scheme

    let article: NewsArticle
    let brandHex: String
    let index: Int
    let translatedTitle: String?
    let isBookmarked: Bool
    let isSelected: Bool
    let reduceMotion: Bool
    let onOpen: () -> Void
    let onToggleBookmark: () -> Void

    public init(
        article: NewsArticle,
        brandHex: String,
        index: Int,
        translatedTitle: String? = nil,
        isBookmarked: Bool,
        isSelected: Bool,
        reduceMotion: Bool = true,
        onOpen: @escaping () -> Void,
        onToggleBookmark: @escaping () -> Void
    ) {
        self.article = article
        self.brandHex = brandHex
        self.index = index
        self.translatedTitle = translatedTitle
        self.isBookmarked = isBookmarked
        self.isSelected = isSelected
        self.reduceMotion = reduceMotion
        self.onOpen = onOpen
        self.onToggleBookmark = onToggleBookmark
    }

    public var body: some View {
        let displayTitle = translatedTitle ?? article.title
        let shape = RoundedRectangle(cornerRadius: AnimaRadius.lg, style: .continuous)

        ZStack(alignment: .topTrailing) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 7) {
                        PublisherMonogramBadge(
                            sourceName: article.sourceName,
                            brandHex: brandHex,
                            size: 18
                        )
                        Text(article.sourceName)
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.leading, 5)
                    .padding(.trailing, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.black.opacity(0.55)))
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6)
                    )
                    .padding(.trailing, 38)

                    Spacer(minLength: 28)

                    Text(displayTitle)
                        .font(AnimaTypography.secondaryHeroTitle)
                        .foregroundStyle(.white)
                        .lineSpacing(2.5)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 10) {
                        RelativeTimestampText(date: article.publishedAt)
                        Text("·")
                        Text("\(article.estimatedReadMinutes) min read")
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                            .accessibilityHidden(true)
                    }
                    .font(AnimaTypography.meta)
                    .foregroundStyle(Color.white.opacity(0.84))
                }
                .padding(AnimaSpacing.lg)
                .frame(maxWidth: .infinity, minHeight: 236, maxHeight: 236, alignment: .bottomLeading)
                .background {
                    ZStack {
                        ArticleThumbnailView(
                            article: article,
                            brandHex: brandHex,
                            maxPixelSize: 540
                        )

                        LinearGradient(
                            stops: [
                                .init(color: Color.black.opacity(0.12), location: 0.0),
                                .init(color: Color.black.opacity(0.46), location: 0.48),
                                .init(color: Color(hex: "#0A0908").opacity(0.9), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                }
                .contentShape(shape)
            }
            .buttonStyle(AnimaPressableButtonStyle())
            .accessibilityLabel("\(article.sourceName): \(displayTitle)")

            Button(action: onToggleBookmark) {
                Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(isBookmarked ? AnimaPalette.bookmarkActiveOnPhoto : .white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.black.opacity(0.72)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6))
            }
            .buttonStyle(AnimaIconButtonStyle(size: 30))
            .padding(18)
            .accessibilityLabel(isBookmarked ? "Remove bookmark" : "Bookmark story")
            .accessibilityHint(displayTitle)
        }
        .frame(maxWidth: .infinity)
        .clipShape(shape)
        .overlay {
            if isSelected {
                shape
                    .strokeBorder(AnimaPalette.accentPrimary(scheme), lineWidth: 1.5)
                    .allowsHitTesting(false)
            } else {
                shape
                    .strokeBorder(AnimaPalette.specularBorder(scheme), lineWidth: 1.0)
                    .allowsHitTesting(false)
            }
        }
        .animaArticleContextMenu(
            article: article,
            isBookmarked: isBookmarked,
            onOpen: onOpen,
            onToggleBookmark: onToggleBookmark
        )
    }
}

// MARK: - Frontier Lab Release Compact Ribbon Card

public struct FrontierLabChipCard: View {
    @Environment(\.colorScheme) private var scheme

    let article: NewsArticle
    let brandHex: String
    let translatedTitle: String?
    let isSelected: Bool
    let reduceMotion: Bool
    let onOpen: () -> Void

    public init(
        article: NewsArticle,
        brandHex: String,
        translatedTitle: String? = nil,
        isSelected: Bool,
        reduceMotion: Bool = true,
        onOpen: @escaping () -> Void
    ) {
        self.article = article
        self.brandHex = brandHex
        self.translatedTitle = translatedTitle
        self.isSelected = isSelected
        self.reduceMotion = reduceMotion
        self.onOpen = onOpen
    }

    public var body: some View {
        let displayTitle = translatedTitle ?? article.title
        let chipShape = RoundedRectangle(cornerRadius: AnimaRadius.md, style: .continuous)

        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    PublisherMonogramBadge(
                        sourceName: article.sourceName,
                        brandHex: brandHex,
                        size: 19
                    )
                    Text(article.sourceName)
                        .font(AnimaTypography.badge)
                        .foregroundStyle(AnimaPalette.textSecondary(scheme))
                        .lineLimit(1)
                    Spacer()
                    RelativeTimestampText(date: article.publishedAt)
                        .font(AnimaTypography.meta)
                        .foregroundStyle(AnimaPalette.textMuted(scheme))
                        .lineLimit(1)
                }

                Text(displayTitle)
                    .font(.system(size: 14.5, weight: .semibold, design: .serif))
                    .foregroundStyle(AnimaPalette.textPrimary(scheme))
                    .lineSpacing(2)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(width: 292, height: 108, alignment: .topLeading)
            .animaCardSurface(cornerRadius: AnimaRadius.md, isSelected: isSelected)
            .contentShape(chipShape)
        }
        .buttonStyle(AnimaPressableButtonStyle())
        .animaArticleContextMenu(
            article: article,
            onOpen: onOpen
        )
        .accessibilityLabel("\(article.sourceName): \(displayTitle)")
    }
}
