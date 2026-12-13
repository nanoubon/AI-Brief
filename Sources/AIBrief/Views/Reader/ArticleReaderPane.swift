import SwiftUI
import AppKit
import AIBriefCore

public struct ArticleReaderPane: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.animaReduceMotion) private var reduceMotion
    @Namespace private var modeNamespace

    @Bindable var store: NewsStore
    let article: NewsArticle

    @State private var webController = WebViewController()
    @State private var hasMountedWebForArticle = false
    @State private var paneWidth: CGFloat = 560
    @State private var didCopyLink = false
    @State private var copyResetTask: Task<Void, Never>?
    /// Fades the article body in when switching stories inside an already-open pane.
    @State private var articleReveal: CGFloat = 1

    public init(store: NewsStore, article: NewsArticle) {
        self.store = store
        self.article = article
    }

    public var body: some View {
        let brandHex = store.sourceBrandMap[article.sourceID] ?? article.category.accentHex
        let toolbarHorizontalPadding: CGFloat = paneWidth < 520 ? AnimaSpacing.sm : (paneWidth < 590 ? 14 : 18)

        VStack(spacing: 0) {
            readerToolbar
                .padding(.horizontal, toolbarHorizontalPadding)
                .padding(.vertical, AnimaSpacing.sm)

            // Crisp brand-tinted hairline separator
            HStack(spacing: 0) {
                Rectangle()
                    .fill(Color(hex: brandHex))
                    .frame(width: 64, height: 1.5)
                Rectangle()
                    .fill(AnimaPalette.divider(scheme))
                    .frame(height: 0.75)
            }

            ZStack {
                readerScrollContent(brandHex: brandHex)
                    .opacity(store.readerDisplayMode == .reader ? 1 : 0)
                    .allowsHitTesting(store.readerDisplayMode == .reader)
                    .accessibilityHidden(store.readerDisplayMode != .reader)

                if hasMountedWebForArticle {
                    webContent
                        .opacity(store.readerDisplayMode == .web ? 1 : 0)
                        .allowsHitTesting(store.readerDisplayMode == .web)
                        .accessibilityHidden(store.readerDisplayMode != .web)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
            if abs(newWidth - paneWidth) >= 2 {
                paneWidth = newWidth
            }
        }
        .background(
            AnimaPalette.readerSurface(scheme)
                .ignoresSafeArea()
        )
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(AnimaPalette.divider(scheme))
                .frame(width: 0.85)
                .ignoresSafeArea()
        }
        .onAppear {
            if store.readerDisplayMode == .web {
                hasMountedWebForArticle = true
            }
        }
        .onChange(of: store.readerDisplayMode) { _, mode in
            if mode == .web {
                hasMountedWebForArticle = true
            }
        }
        .onChange(of: article.id) { _, _ in
            webController.loadError = nil
            hasMountedWebForArticle = (store.readerDisplayMode == .web)
        }
        .onDisappear {
            copyResetTask?.cancel()
        }
    }

    private var readerToolbar: some View {
        let isCompact = paneWidth < 520
        let isMedium = paneWidth < 590
        let toolbarSpacing: CGFloat = isMedium ? 6 : AnimaSpacing.xs
        let actionIconSize: CGFloat = isMedium ? 28 : 30

        return HStack(spacing: toolbarSpacing) {
            // Reader / Full Web Segmented Pill
            HStack(spacing: 3) {
                ForEach(ReaderDisplayMode.allCases) { mode in
                    let isActive = store.readerDisplayMode == mode
                    let showLabel = !isCompact || isActive
                    let modeLabel = (isCompact || isMedium) && mode == .web ? "Web" : mode.displayName

                    Button {
                        withAnimation(AnimaMotion.resolved(AnimaMotion.snappySpring, reduceMotion: reduceMotion)) {
                            store.readerDisplayMode = mode
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: mode.symbolName)
                                .font(.system(size: 11, weight: .semibold))
                                .accessibilityHidden(true)
                            if showLabel {
                                Text(modeLabel)
                                    .font(.system(.caption, weight: isActive ? .semibold : .medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                        .foregroundStyle(isActive ? AnimaPalette.textPrimary(scheme) : AnimaPalette.textSecondary(scheme))
                        .padding(.horizontal, isCompact ? (isActive ? 8 : 7) : (isMedium ? 8 : 10))
                        .padding(.vertical, 5)
                        .background {
                            if isActive {
                                Capsule()
                                    .fill(AnimaPalette.accentPrimary(scheme).opacity(scheme == .dark ? 0.24 : 0.14))
                                    .matchedGeometryEffect(id: "readerMode", in: modeNamespace)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(AnimaPressableButtonStyle())
                    .accessibilityLabel("\(mode.displayName) view")
                    .accessibilityAddTraits(isActive ? .isSelected : [])
                    .help("\(mode.displayName) View")
                }
            }
            .padding(3)
            .animaGlassSurface(cornerRadius: AnimaRadius.pill)

            if store.readerDisplayMode == .reader {
                let translateLabel: String = {
                    if store.isShowingTranslatedReader {
                        return isMedium ? store.translationLanguage.shortBadge : store.translationLanguage.nativeName
                    }
                    return isMedium
                        ? store.translationLanguage.shortBadge
                        : "Translate · \(store.translationLanguage.shortBadge)"
                }()

                HStack(spacing: 2) {
                    Button {
                        store.toggleReaderTranslation()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: store.isShowingTranslatedReader ? "character.bubble.fill" : "character.bubble")
                                .contentTransition(.symbolEffect(.replace))
                                .font(.system(size: 11, weight: .semibold))
                                .accessibilityHidden(true)
                            Text(translateLabel)
                                .font(.system(.caption, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(
                            store.isShowingTranslatedReader
                                ? (scheme == .dark ? AnimaPalette.accentGlow(scheme) : AnimaPalette.accentPrimary(scheme))
                                : AnimaPalette.textPrimary(scheme)
                        )
                        .padding(.horizontal, isCompact ? 7 : 9)
                        .padding(.vertical, 5)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(AnimaPressableButtonStyle())
                    .disabled(store.isLoadingReader)
                    .accessibilityLabel(
                        store.isShowingTranslatedReader
                            ? "Show original English article"
                            : "Translate article offline to \(store.translationLanguage.englishName)"
                    )
                    .accessibilityAddTraits(store.isShowingTranslatedReader ? .isSelected : [])
                    .help("Translate on-device (⌘T)")

                    Menu {
                        ForEach(TranslationTargetLanguage.allCases) { lang in
                            Button {
                                store.changeTranslationLanguage(lang)
                            } label: {
                                Label(
                                    "\(lang.nativeName) (\(lang.englishName))",
                                    systemImage: store.translationLanguage == lang ? "checkmark" : "globe"
                                )
                            }
                        }
                        Divider()
                        Button {
                            store.openSettings(tab: .translation)
                        } label: {
                            Label("Translation Settings…", systemImage: "slider.horizontal.3")
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(AnimaPalette.textSecondary(scheme))
                            .frame(width: 28, height: 28)
                            .contentShape(Circle())
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 28, height: 28)
                    .accessibilityLabel("Choose translation target language")
                    .help("Choose Translation Language")
                }
                .padding(.horizontal, AnimaSpacing.xxs)
                .padding(.vertical, 2)
                .animaGlassSurface(
                    cornerRadius: AnimaRadius.pill,
                    tint: store.isShowingTranslatedReader ? AnimaPalette.accentPrimary(scheme).opacity(0.24) : nil,
                    isHighlighted: store.isShowingTranslatedReader
                )

                HStack(spacing: 2) {
                    Button {
                        store.readerFontSize = max(14, store.readerFontSize - 1)
                    } label: {
                        Text("A-")
                            .font(.system(size: 11, weight: .semibold, design: .serif))
                    }
                    .buttonStyle(AnimaIconButtonStyle(size: 28))
                    .disabled(store.readerFontSize <= 14)
                    .accessibilityLabel("Decrease reader text size")
                    .help("Decrease Reader Text Size")

                    Button {
                        store.readerFontSize = min(23, store.readerFontSize + 1)
                    } label: {
                        Text("A+")
                            .font(.system(size: 12.5, weight: .semibold, design: .serif))
                    }
                    .buttonStyle(AnimaIconButtonStyle(size: 28))
                    .disabled(store.readerFontSize >= 23)
                    .accessibilityLabel("Increase reader text size")
                    .help("Increase Reader Text Size")
                }
                .foregroundStyle(AnimaPalette.textSecondary(scheme))
                .padding(.horizontal, AnimaSpacing.xxs)
                .padding(.vertical, 2)
                .animaGlassSurface(cornerRadius: AnimaRadius.pill)
            } else {
                HStack(spacing: 2) {
                    Button { webController.goBack() } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(AnimaIconButtonStyle(size: 28))
                    .disabled(!webController.canGoBack)
                    .accessibilityLabel("Navigate back")
                    .help("Back")

                    Button { webController.goForward() } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(AnimaIconButtonStyle(size: 28))
                    .disabled(!webController.canGoForward)
                    .accessibilityLabel("Navigate forward")
                    .help("Forward")

                    Button { webController.reload() } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(AnimaIconButtonStyle(size: 28))
                    .accessibilityLabel("Reload web page")
                    .help("Reload Page")
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AnimaPalette.textSecondary(scheme))
                .padding(.horizontal, AnimaSpacing.xxs)
                .padding(.vertical, 2)
                .animaGlassSurface(cornerRadius: AnimaRadius.pill)
            }

            Spacer(minLength: 4)

            let bookmarked = store.isBookmarked(article)
            Button {
                store.toggleBookmark(article)
            } label: {
                bookmarkIcon(isBookmarked: bookmarked)
            }
            .buttonStyle(AnimaIconButtonStyle(size: actionIconSize))
            .animaGlassSurface(cornerRadius: AnimaRadius.pill)
            .accessibilityLabel(bookmarked ? "Remove bookmark" : "Bookmark article")
            .help("Bookmark (⌘B)")

            Button {
                copyArticleLink()
            } label: {
                Image(systemName: didCopyLink ? "checkmark" : "link")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(didCopyLink ? AnimaPalette.statusSuccess(scheme) : AnimaPalette.textSecondary(scheme))
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(AnimaIconButtonStyle(size: actionIconSize))
            .animaGlassSurface(cornerRadius: AnimaRadius.pill)
            .accessibilityLabel(didCopyLink ? "Link copied" : "Copy article link")
            .help("Copy Article Link")

            Button {
                NSWorkspace.shared.open(article.link)
            } label: {
                Image(systemName: "arrow.up.right.square")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(AnimaPalette.textSecondary(scheme))
            }
            .buttonStyle(AnimaIconButtonStyle(size: actionIconSize))
            .animaGlassSurface(cornerRadius: AnimaRadius.pill)
            .accessibilityLabel("Open article in default browser")
            .help("Open in Default Browser")

            Button {
                store.closeReader()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AnimaPalette.textSecondary(scheme))
            }
            .buttonStyle(AnimaIconButtonStyle(size: actionIconSize))
            .animaGlassSurface(cornerRadius: AnimaRadius.pill)
            .accessibilityLabel("Close reader pane")
            .help("Close Reader (Esc)")
        }
    }

    private func copyArticleLink() {
        copyResetTask?.cancel()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(article.link.absoluteString, forType: .string)
        let animation = AnimaMotion.resolved(AnimaMotion.snappySpring, reduceMotion: reduceMotion)
        withAnimation(animation) { didCopyLink = true }
        copyResetTask = Task {
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            withAnimation(animation) { didCopyLink = false }
        }
    }

    private func readerScrollContent(brandHex: String) -> some View {
        let activeTranslation = store.activeReaderTranslation(for: article)

        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear
                        .frame(height: 0)
                        .id("readerTop")

                    VStack(alignment: .leading, spacing: AnimaSpacing.lg) {
                        HStack(spacing: 10) {
                            HStack(spacing: 7) {
                                PublisherMonogramBadge(
                                    sourceName: article.sourceName,
                                    brandHex: brandHex,
                                    size: 20
                                )
                                Text(article.sourceName)
                                    .font(.system(size: 12.5, weight: .semibold))
                            }
                            .foregroundStyle(AnimaPalette.textPrimary(scheme))

                            Text(article.category.shortName.uppercased())
                                .font(AnimaTypography.kicker)
                                .tracking(1.2)
                                .foregroundStyle(article.category.accentTextColor(for: scheme))

                            Spacer()

                            let readMinutes = store.readerDocument?.estimatedReadMinutes ?? article.estimatedReadMinutes
                            Label("\(readMinutes) min read", systemImage: "book")
                                .font(AnimaTypography.meta)
                                .foregroundStyle(AnimaPalette.textMuted(scheme))
                        }

                        Text(activeTranslation?.translatedTitle ?? article.title)
                            .font(AnimaTypography.readerTitle)
                            .foregroundStyle(AnimaPalette.textPrimary(scheme))
                            .lineSpacing(3.5)
                            .textSelection(.enabled)
                            .accessibilityAddTraits(.isHeader)

                        HStack(spacing: AnimaSpacing.sm) {
                            if let author = article.author {
                                Label("By \(author)", systemImage: "person.text.rectangle")
                            }
                            Label(article.publishedAt.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
                        }
                        .font(AnimaTypography.subheadline)
                        .foregroundStyle(AnimaPalette.textSecondary(scheme))

                        if let heroURL = article.imageURL ?? store.readerDocument?.heroImageURL {
                            let imgShape = RoundedRectangle(cornerRadius: AnimaRadius.md, style: .continuous)
                            ArticleThumbnailView(
                                article: article,
                                brandHex: brandHex,
                                maxPixelSize: 800,
                                overrideImageURL: heroURL
                            )
                            .frame(height: 250)
                            .clipShape(imgShape)
                            .overlay(
                                imgShape
                                    .strokeBorder(AnimaPalette.specularBorder(scheme), lineWidth: 0.9)
                            )
                        }

                        if store.isTranslatingReader {
                            translationProgressBanner
                        } else if let error = store.readerTranslationError {
                            translationErrorBanner(error)
                        } else if let activeTranslation {
                            translatedAttributionStrip(engineUsed: activeTranslation.engineUsed)
                        }

                        Rectangle()
                            .fill(AnimaPalette.divider(scheme))
                            .frame(height: 0.75)

                        if store.isLoadingReader {
                            ReaderSkeletonView()
                                .transition(.opacity)
                        } else if let doc = store.readerDocument {
                            if !doc.extractionSucceeded {
                                fallbackNoticeBanner
                            }

                            let blocks = activeTranslation?.resolvedBlocks(from: doc.blocks) ?? doc.blocks
                            let firstParagraphID = blocks.first {
                                if case .paragraph = $0 { return true }
                                return false
                            }?.id
                            VStack(alignment: .leading, spacing: AnimaSpacing.md) {
                                ForEach(blocks) { block in
                                    let isPendingBlock = store.isTranslatingReader
                                        && activeTranslation?.translatedBlocks[block.id] == nil
                                        && block.isTranslatable
                                    renderBlock(block, brandHex: brandHex, isLeadParagraph: block.id == firstParagraphID)
                                        .opacity(isPendingBlock ? 0.58 : 1.0)
                                        .animation(
                                            AnimaMotion.resolved(AnimaMotion.hover, reduceMotion: reduceMotion),
                                            value: isPendingBlock
                                        )
                                }
                            }
                            .textSelection(.enabled)
                            .transition(.opacity.combined(with: .offset(y: 8)))
                        }

                        HStack(spacing: AnimaSpacing.sm) {
                            Button {
                                store.readerDisplayMode = .web
                            } label: {
                                Label("View Original Article in App", systemImage: "safari")
                                    .font(AnimaTypography.subheadline)
                                    .foregroundStyle(AnimaPalette.textPrimary(scheme))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, AnimaSpacing.xs)
                                    .animaGlassSurface(cornerRadius: AnimaRadius.pill, isHighlighted: true)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(AnimaPressableButtonStyle())

                            Button {
                                NSWorkspace.shared.open(article.link)
                            } label: {
                                Label("Open in Browser", systemImage: "arrow.up.right")
                                    .font(AnimaTypography.subheadline)
                                    .foregroundStyle(AnimaPalette.textSecondary(scheme))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, AnimaSpacing.xs)
                                    .animaGlassSurface(cornerRadius: AnimaRadius.pill)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(AnimaPressableButtonStyle())
                        }
                        .padding(.top, AnimaSpacing.md)
                        .padding(.bottom, AnimaSpacing.xxl)
                    }
                    .frame(maxWidth: 660, alignment: .leading)
                    .padding(.horizontal, 28)
                    .padding(.top, AnimaSpacing.xl)
                    .frame(maxWidth: .infinity)
                    .opacity(articleReveal)
                    .offset(y: (1 - articleReveal) * 10)
                }
            }
            .onChange(of: article.id) { _, _ in
                proxy.scrollTo("readerTop", anchor: .top)
                guard !reduceMotion else { return }
                var instant = Transaction()
                instant.disablesAnimations = true
                withTransaction(instant) { articleReveal = 0 }
                withAnimation(AnimaMotion.editorialSpring) { articleReveal = 1 }
            }
        }
    }

    @ViewBuilder
    private func bookmarkIcon(isBookmarked: Bool) -> some View {
        let icon = Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(isBookmarked ? AnimaPalette.statusWarning(scheme) : AnimaPalette.textSecondary(scheme))
            .contentTransition(.symbolEffect(.replace))
        if reduceMotion {
            icon
        } else {
            icon.symbolEffect(.bounce, value: isBookmarked)
        }
    }

    private var translationProgressBanner: some View {
        let total = max(1, store.readerTranslationTotal)
        let ratio = min(1.0, Double(store.readerTranslationCompleted) / Double(total))

        return VStack(alignment: .leading, spacing: AnimaSpacing.xs) {
            HStack(spacing: AnimaSpacing.xs) {
                Image(systemName: "character.bubble")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AnimaPalette.accentGlow(scheme))
                    .symbolEffect(.pulse, isActive: !reduceMotion)
                    .accessibilityHidden(true)

                Text("Translating offline to \(store.translationLanguage.nativeName)…")
                    .font(AnimaTypography.subheadline)
                    .foregroundStyle(AnimaPalette.textPrimary(scheme))

                Spacer()

                Text("\(store.readerTranslationCompleted)/\(total)")
                    .font(AnimaTypography.meta)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(AnimaPalette.accentPrimary(scheme))
            }

            ProgressView(value: ratio)
                .tint(AnimaPalette.accentPrimary(scheme))
                .animation(AnimaMotion.resolved(AnimaMotion.snappySpring, reduceMotion: reduceMotion), value: ratio)

            Text("Running 100% on-device via \(store.readerTranslationEngineLabel)")
                .font(AnimaTypography.caption)
                .foregroundStyle(AnimaPalette.textMuted(scheme))
        }
        .padding(14)
        .animaCardSurface(cornerRadius: AnimaRadius.md, isHighlighted: true)
    }

    private func translatedAttributionStrip(engineUsed: String) -> some View {
        HStack(spacing: AnimaSpacing.xs) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 12.5))
                .foregroundStyle(AnimaPalette.statusSuccess(scheme))
                .accessibilityHidden(true)

            Text("Translated offline (\(store.translationLanguage.nativeName)) · \(engineUsed)")
                .font(AnimaTypography.caption)
                .foregroundStyle(AnimaPalette.textSecondary(scheme))

            Spacer()

            Button {
                store.toggleReaderTranslation()
            } label: {
                Text("Show Original")
                    .font(AnimaTypography.caption)
                    .foregroundStyle(AnimaPalette.accentPrimary(scheme))
                    .padding(.horizontal, AnimaSpacing.xs)
                    .padding(.vertical, AnimaSpacing.xxs)
                    .contentShape(Rectangle())
            }
            .buttonStyle(AnimaPressableButtonStyle())
        }
        .padding(.horizontal, AnimaSpacing.sm)
        .padding(.vertical, AnimaSpacing.xs)
        .animaCardSurface(cornerRadius: AnimaRadius.sm)
    }

    private func translationErrorBanner(_ message: String) -> some View {
        HStack(spacing: AnimaSpacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AnimaPalette.statusDanger(scheme))
                .accessibilityHidden(true)

            Text(message)
                .font(AnimaTypography.caption)
                .foregroundStyle(AnimaPalette.textSecondary(scheme))

            Spacer()

            Button {
                store.translateCurrentArticle()
            } label: {
                Text("Retry")
                    .font(AnimaTypography.caption)
                    .foregroundStyle(AnimaPalette.accentButtonForeground(scheme))
                    .padding(.horizontal, AnimaSpacing.sm)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(AnimaPalette.accentButtonFill(scheme)))
                    .contentShape(Capsule())
            }
            .buttonStyle(AnimaPressableButtonStyle())
        }
        .padding(AnimaSpacing.sm)
        .animaCardSurface(cornerRadius: AnimaRadius.sm)
    }

    private var fallbackNoticeBanner: some View {
        HStack(spacing: AnimaSpacing.sm) {
            Image(systemName: "doc.text.viewfinder")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(AnimaPalette.accentPrimary(scheme))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Showing RSS Preview")
                    .font(AnimaTypography.subheadline)
                    .foregroundStyle(AnimaPalette.textPrimary(scheme))
                Text("This publisher renders its full story dynamically. Switch to Full Web for the complete interactive page.")
                    .font(AnimaTypography.caption)
                    .foregroundStyle(AnimaPalette.textSecondary(scheme))
            }

            Spacer()

            Button {
                store.readerDisplayMode = .web
            } label: {
                Text("Full Web")
                    .font(AnimaTypography.caption)
                    .foregroundStyle(AnimaPalette.accentButtonForeground(scheme))
                    .padding(.horizontal, AnimaSpacing.sm)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(AnimaPalette.accentButtonFill(scheme)))
                    .contentShape(Capsule())
            }
            .buttonStyle(AnimaPressableButtonStyle())
        }
        .padding(14)
        .animaCardSurface(cornerRadius: AnimaRadius.md, isHighlighted: true)
    }

    @ViewBuilder
    private func renderBlock(_ block: ReaderBlock, brandHex: String, isLeadParagraph: Bool = false) -> some View {
        switch block {
        case .heading(_, let level, let text):
            Text(text)
                .font(AnimaTypography.readerHeading(level: level))
                .foregroundStyle(AnimaPalette.textPrimary(scheme))
                .padding(.top, AnimaSpacing.xs)
                .accessibilityAddTraits(.isHeader)

        case .paragraph(_, let text):
            Text(text)
                .font(AnimaTypography.readerProse(size: isLeadParagraph ? store.readerFontSize + 1.5 : store.readerFontSize))
                .foregroundStyle(AnimaPalette.textPrimary(scheme).opacity(isLeadParagraph ? 0.98 : 0.91))
                .lineSpacing(7.5)

        case .quote(_, let text):
            let quoteShape = RoundedRectangle(cornerRadius: AnimaRadius.sm, style: .continuous)
            HStack(alignment: .top, spacing: 14) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(hex: brandHex))
                    .frame(width: 3.5)

                Text(text)
                    .font(.system(size: store.readerFontSize + 0.5, weight: .regular, design: .serif).italic())
                    .foregroundStyle(AnimaPalette.textPrimary(scheme).opacity(0.90))
                    .lineSpacing(6.5)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: brandHex).opacity(scheme == .dark ? 0.08 : 0.06), in: quoteShape)
            .overlay(
                quoteShape
                    .strokeBorder(Color(hex: brandHex).opacity(0.24), lineWidth: 0.85)
            )
            .padding(.vertical, AnimaSpacing.xxs)

        case .code(_, let text):
            let codeShape = RoundedRectangle(cornerRadius: AnimaRadius.sm, style: .continuous)
            ScrollView(.horizontal, showsIndicators: true) {
                Text(text)
                    .font(.system(size: 12.5, weight: .regular, design: .monospaced))
                    .foregroundStyle(AnimaPalette.textPrimary(scheme))
                    .padding(14)
            }
            .background(AnimaPalette.codeBlockSurface(scheme), in: codeShape)
            .overlay(
                codeShape
                    .strokeBorder(AnimaPalette.divider(scheme), lineWidth: 0.85)
            )

        case .bulletList(_, let items):
            VStack(alignment: .leading, spacing: AnimaSpacing.xs) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 10) {
                        Circle()
                            .fill(Color(hex: brandHex))
                            .frame(width: 5.5, height: 5.5)
                            .padding(.top, AnimaSpacing.xs)
                            .accessibilityHidden(true)

                        Text(item)
                            .font(AnimaTypography.readerProse(size: store.readerFontSize - 0.5))
                            .foregroundStyle(AnimaPalette.textPrimary(scheme).opacity(0.90))
                            .lineSpacing(6)
                    }
                }
            }
            .padding(.leading, AnimaSpacing.xxs)

        case .image(_, let url, let caption):
            VStack(alignment: .leading, spacing: 6) {
                InlineReaderImage(url: url)
                if let caption {
                    Text(caption)
                        .font(AnimaTypography.caption)
                        .foregroundStyle(AnimaPalette.textMuted(scheme))
                }
            }
            .padding(.vertical, AnimaSpacing.xxs)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(caption.map { "Illustration: \($0)" } ?? "Article illustration")
            .accessibilityAddTraits(.isImage)
        }
    }

    private var webContent: some View {
        ZStack {
            ArticleWebView(url: article.link, controller: webController)

            if let loadError = webController.loadError {
                ZStack {
                    AnimaPalette.readerSurface(scheme)

                    VStack(spacing: AnimaSpacing.md) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(AnimaPalette.statusDanger(scheme))
                            .accessibilityHidden(true)

                        VStack(spacing: AnimaSpacing.xxs) {
                            Text("Couldn’t Load Full Web Page")
                                .font(AnimaTypography.sectionHeading)
                                .foregroundStyle(AnimaPalette.textPrimary(scheme))

                            Text(loadError)
                                .font(AnimaTypography.caption)
                                .foregroundStyle(AnimaPalette.textSecondary(scheme))
                                .multilineTextAlignment(.center)
                                .lineLimit(3)
                        }

                        HStack(spacing: AnimaSpacing.sm) {
                            Button {
                                webController.reload()
                            } label: {
                                Label("Retry", systemImage: "arrow.clockwise")
                                    .font(AnimaTypography.subheadline)
                                    .foregroundStyle(AnimaPalette.accentButtonForeground(scheme))
                                    .padding(.horizontal, AnimaSpacing.md)
                                    .padding(.vertical, AnimaSpacing.xs)
                                    .background(Capsule().fill(AnimaPalette.accentButtonFill(scheme)))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(AnimaPressableButtonStyle())

                            Button {
                                NSWorkspace.shared.open(article.link)
                            } label: {
                                Label("Open in Browser", systemImage: "arrow.up.right.square")
                                    .font(AnimaTypography.subheadline)
                                    .foregroundStyle(AnimaPalette.textPrimary(scheme))
                                    .padding(.horizontal, AnimaSpacing.md)
                                    .padding(.vertical, AnimaSpacing.xs)
                                    .animaGlassSurface(cornerRadius: AnimaRadius.pill)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(AnimaPressableButtonStyle())
                        }
                    }
                    .padding(AnimaSpacing.xl)
                    .frame(maxWidth: 400)
                    .animaCardSurface(cornerRadius: AnimaRadius.md, isHighlighted: true)
                    .padding(AnimaSpacing.xl)
                }
            }
        }
    }
}

private struct InlineReaderImage: View {
    @Environment(\.colorScheme) private var scheme
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: AnimaRadius.sm, style: .continuous)
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 360)
                    .clipShape(shape)
                    .overlay(
                        shape
                            .strokeBorder(AnimaPalette.specularBorder(scheme), lineWidth: 0.85)
                    )
            }
        }
        .task(id: url) {
            if let cached = ImageMemoryCache.shared.cachedImage(for: url, maxPixelSize: 1200) {
                image = cached
                return
            }
            image = nil
            let loaded = await ImageMemoryCache.shared.loadImage(from: url, maxPixelSize: 1200)
            if !Task.isCancelled, let loaded {
                image = loaded
            }
        }
    }
}
