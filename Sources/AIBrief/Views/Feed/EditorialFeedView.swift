import SwiftUI
import AIBriefCore

private struct MagazineGridRow: Identifiable {
    let id: String
    let items: [NewsArticle]
}

public struct EditorialFeedView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isWindowFullScreen) private var isWindowFullScreen

    @Bindable var store: NewsStore
    @State private var feedWidth: CGFloat = 900

    private var isCompactBar: Bool {
        feedWidth < 680
    }

    private var isUltraCompactBar: Bool {
        feedWidth < 520
    }

    private var gridColumnCount: Int {
        let horizontalPadding: CGFloat = isCompactBar ? AnimaSpacing.md * 2 : AnimaSpacing.xl * 2
        let usableWidth = max(280, feedWidth - horizontalPadding)
        return max(1, Int((usableWidth + AnimaSpacing.lg) / (300 + AnimaSpacing.lg)))
    }

    /// Navigation changes that should reset the scroll offset back to the top of the feed.
    private var scrollResetKey: String {
        "\(store.selectedCategory.rawValue)|\(store.selectedSourceID ?? "")|\(store.sortOrder.rawValue)|\(store.layoutMode.rawValue)"
    }

    public init(store: NewsStore) {
        self.store = store
    }

    private func chunkedGridRows(from articles: [NewsArticle], columnCount: Int) -> [MagazineGridRow] {
        guard !articles.isEmpty else { return [] }
        let step = max(1, columnCount)
        var rows: [MagazineGridRow] = []
        rows.reserveCapacity((articles.count + step - 1) / step)
        var index = 0
        while index < articles.count {
            let end = min(index + step, articles.count)
            let slice = Array(articles[index..<end])
            rows.append(MagazineGridRow(id: slice[0].id, items: slice))
            index = end
        }
        return rows
    }

    public var body: some View {
        let brandMap = store.sourceBrandMap
        let colCount = gridColumnCount
        let gridRows = store.layoutMode == .magazine
            ? chunkedGridRows(from: store.gridArticles, columnCount: colCount)
            : []

        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                FeedTopControlBar(
                    store: store,
                    isCompactBar: isCompactBar,
                    isUltraCompactBar: isUltraCompactBar,
                    reduceMotion: true
                )
                .padding(.horizontal, isUltraCompactBar ? AnimaSpacing.sm : (isCompactBar ? AnimaSpacing.md : 22))
                .padding(.top, (store.isSidebarVisible || isWindowFullScreen) ? AnimaSpacing.lg : 36)
                .padding(.bottom, AnimaSpacing.xs)

                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        // Single flat LazyVStack (zero nested LazyVGrid / LazyVStack) for true O(1) macOS scrolling.
                        LazyVStack(alignment: .leading, spacing: store.layoutMode == .magazine ? AnimaSpacing.lg : AnimaSpacing.sm) {
                            Color.clear
                                .frame(height: 0)
                                .id("feedTop")

                            FeedMastheadView(store: store, reduceMotion: true)
                                .padding(.bottom, AnimaSpacing.xs)

                            if let translationError = store.feedTranslationError {
                                feedTranslationErrorBanner(translationError)
                            }

                            if store.isColdStartLoading && store.articles.isEmpty {
                                EditorialSkeletonGrid(
                                    layoutMode: store.layoutMode,
                                    reduceMotion: true
                                )
                            } else if store.filteredArticles.isEmpty {
                                emptyStateView
                                    .padding(.top, 40)
                            } else {
                                if store.shouldShowHeroSpotlight, let hero = store.heroArticle {
                                    let heroTranslated = store.cardTranslation(for: hero)
                                    HeroSpotlightCard(
                                        article: hero,
                                        brandHex: brandMap[hero.sourceID] ?? hero.category.accentHex,
                                        translatedTitle: heroTranslated?.translatedTitle,
                                        translatedSummary: heroTranslated?.translatedSummary,
                                        isBookmarked: store.isBookmarked(hero),
                                        isSelected: store.selectedArticle?.id == hero.id,
                                        reduceMotion: true,
                                        onOpen: { store.selectArticle(hero) },
                                        onToggleBookmark: { store.toggleBookmark(hero) }
                                    )

                                    let secondaryDuo = store.secondaryFeatureArticles
                                    if secondaryDuo.count == 2 {
                                        if feedWidth < 580 {
                                            VStack(spacing: 14) {
                                                secondaryDuoCards(secondaryDuo, brandMap: brandMap)
                                            }
                                        } else {
                                            HStack(spacing: 18) {
                                                secondaryDuoCards(secondaryDuo, brandMap: brandMap)
                                            }
                                        }
                                    }

                                    let labs = store.frontierLabHighlights
                                    if !labs.isEmpty {
                                        VStack(alignment: .leading, spacing: AnimaSpacing.sm) {
                                            sectionDividerHeader(title: "From the labs")

                                            ScrollView(.horizontal, showsIndicators: false) {
                                                HStack(spacing: 14) {
                                                    ForEach(labs) { labArticle in
                                                        let labTrans = store.cardTranslation(for: labArticle)
                                                        FrontierLabChipCard(
                                                            article: labArticle,
                                                            brandHex: brandMap[labArticle.sourceID] ?? labArticle.category.accentHex,
                                                            translatedTitle: labTrans?.translatedTitle,
                                                            isSelected: store.selectedArticle?.id == labArticle.id,
                                                            reduceMotion: true,
                                                            onOpen: { store.selectArticle(labArticle) }
                                                        )
                                                    }
                                                }
                                            }
                                        }
                                        .padding(.top, AnimaSpacing.xs)
                                    }

                                    if !store.gridArticles.isEmpty {
                                        sectionDividerHeader(title: "Latest")
                                        .padding(.top, AnimaSpacing.xs)
                                    }
                                }

                                if store.layoutMode == .magazine {
                                    ForEach(gridRows) { row in
                                        HStack(spacing: AnimaSpacing.lg) {
                                            ForEach(row.items) { article in
                                                let cardTranslated = store.cardTranslation(for: article)
                                                NewsCardView(
                                                    article: article,
                                                    brandHex: brandMap[article.sourceID] ?? article.category.accentHex,
                                                    index: 0,
                                                    translatedTitle: cardTranslated?.translatedTitle,
                                                    translatedSummary: cardTranslated?.translatedSummary,
                                                    isBookmarked: store.isBookmarked(article),
                                                    isRead: store.isRead(article),
                                                    isSelected: store.selectedArticle?.id == article.id,
                                                    shouldAnimateEntrance: false,
                                                    reduceMotion: true,
                                                    onOpen: { store.selectArticle(article) },
                                                    onToggleBookmark: { store.toggleBookmark(article) },
                                                    onToggleRead: { store.setArticleRead(article, isRead: !store.isRead(article)) }
                                                )
                                            }
                                            if row.items.count < colCount {
                                                ForEach(0..<(colCount - row.items.count), id: \.self) { _ in
                                                    Color.clear
                                                        .frame(maxWidth: .infinity, minHeight: 360, maxHeight: 360)
                                                }
                                            }
                                        }
                                        .frame(height: 360)
                                    }
                                } else {
                                    ForEach(store.gridArticles) { article in
                                        let rowTranslated = store.cardTranslation(for: article)
                                        NewsListRowView(
                                            article: article,
                                            brandHex: brandMap[article.sourceID] ?? article.category.accentHex,
                                            index: 0,
                                            translatedTitle: rowTranslated?.translatedTitle,
                                            translatedSummary: rowTranslated?.translatedSummary,
                                            isBookmarked: store.isBookmarked(article),
                                            isRead: store.isRead(article),
                                            isSelected: store.selectedArticle?.id == article.id,
                                            shouldAnimateEntrance: false,
                                            reduceMotion: true,
                                            onOpen: { store.selectArticle(article) },
                                            onToggleBookmark: { store.toggleBookmark(article) },
                                            onToggleRead: { store.setArticleRead(article, isRead: !store.isRead(article)) }
                                        )
                                        .frame(height: 116)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, isCompactBar ? AnimaSpacing.md : AnimaSpacing.xl)
                        .padding(.top, 10)
                        .padding(.bottom, 72)
                    }
                    .onChange(of: scrollResetKey) {
                        scrollProxy.scrollTo("feedTop", anchor: .top)
                    }
                }
            }

            FeedBottomOverlay(store: store, reduceMotion: true)
                .zIndex(20)

            FeedColdStartOverlay(store: store, reduceMotion: true)
                .zIndex(30)
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if abs(newWidth - feedWidth) >= 2 {
                feedWidth = newWidth
            }
        }
    }

    @ViewBuilder
    private func secondaryDuoCards(
        _ articles: [NewsArticle],
        brandMap: [String: String]
    ) -> some View {
        ForEach(Array(articles.enumerated()), id: \.element.id) { idx, item in
            let secTrans = store.cardTranslation(for: item)
            BentoSecondaryCard(
                article: item,
                brandHex: brandMap[item.sourceID] ?? item.category.accentHex,
                index: idx,
                translatedTitle: secTrans?.translatedTitle,
                isBookmarked: store.isBookmarked(item),
                isSelected: store.selectedArticle?.id == item.id,
                reduceMotion: true,
                onOpen: { store.selectArticle(item) },
                onToggleBookmark: { store.toggleBookmark(item) }
            )
        }
    }

    private func feedTranslationErrorBanner(_ message: String) -> some View {
        HStack(spacing: AnimaSpacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AnimaPalette.statusDanger(scheme))
                .accessibilityHidden(true)

            Text(message)
                .font(AnimaTypography.caption)
                .foregroundStyle(AnimaPalette.textPrimary(scheme))
                .lineLimit(2)

            Spacer(minLength: AnimaSpacing.xs)

            Button {
                store.translateVisibleFeedCards()
            } label: {
                Text("Retry")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(AnimaPalette.accentButtonForeground(scheme))
                    .padding(.horizontal, AnimaSpacing.sm)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(AnimaPalette.accentButtonFill(scheme)))
                    .contentShape(Capsule())
            }
            .buttonStyle(AnimaPressableButtonStyle())

            Button {
                store.feedTranslationError = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AnimaPalette.textMuted(scheme))
            }
            .buttonStyle(AnimaIconButtonStyle(size: 28))
            .accessibilityLabel("Dismiss translation error")
        }
        .padding(.horizontal, AnimaSpacing.md)
        .padding(.vertical, 10)
        .animaGlassSurface(
            cornerRadius: AnimaRadius.md,
            tint: AnimaPalette.statusDanger(scheme).opacity(0.18)
        )
    }

    private func sectionDividerHeader(title: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AnimaSpacing.sm) {
            Text(title)
                .font(.system(size: 17, weight: .semibold, design: .serif))
                .italic()
                .foregroundStyle(AnimaPalette.textPrimary(scheme))
            Rectangle()
                .fill(AnimaPalette.divider(scheme))
                .frame(height: 0.75)
                .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + 4 }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: store.selectedCategory == .saved ? "bookmark.slash" : "tray")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(AnimaPalette.textMuted(scheme))
                .accessibilityHidden(true)

            Text(store.selectedCategory == .saved ? "No saved stories yet" : "Nothing matches")
                .font(AnimaTypography.sectionHeading)
                .foregroundStyle(AnimaPalette.textPrimary(scheme))

            Text(
                store.selectedCategory == .saved
                    ? "Bookmark articles from the feed to build your personal AI reading list."
                    : "Try clearing your search query or refreshing the RSS feeds."
            )
            .font(AnimaTypography.body)
            .foregroundStyle(AnimaPalette.textSecondary(scheme))
            .multilineTextAlignment(.center)
            .frame(maxWidth: 360)

            HStack(spacing: 10) {
                if !store.searchQuery.isEmpty || store.selectedCategory != .all || store.selectedSourceID != nil {
                    Button {
                        store.clearFilters()
                    } label: {
                        Text("Clear Filters")
                            .font(AnimaTypography.subheadline)
                            .foregroundStyle(AnimaPalette.textPrimary(scheme))
                            .padding(.horizontal, 14)
                            .padding(.vertical, AnimaSpacing.xs)
                            .animaGlassSurface(cornerRadius: AnimaRadius.pill, isHighlighted: true)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(AnimaPressableButtonStyle())
                }

                Button {
                    Task { await store.refreshAll() }
                } label: {
                    Text("Refresh RSS")
                        .font(AnimaTypography.subheadline)
                        .foregroundStyle(AnimaPalette.textPrimary(scheme))
                        .padding(.horizontal, 14)
                        .padding(.vertical, AnimaSpacing.xs)
                        .animaGlassSurface(cornerRadius: AnimaRadius.pill)
                        .contentShape(Capsule())
                }
                .buttonStyle(AnimaPressableButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(36)
        .animaCardSurface(cornerRadius: AnimaRadius.lg)
    }
}

// MARK: - Isolated Top Control Bar

private struct FeedTopControlBar: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.animaReduceMotion) private var motionReduced
    @Namespace private var pillNamespace
    @Bindable var store: NewsStore
    let isCompactBar: Bool
    let isUltraCompactBar: Bool
    let reduceMotion: Bool

    @FocusState private var isSearchFocused: Bool

    private var activeSectionTitle: String {
        if let sourceID = store.selectedSourceID,
           let source = store.sources.first(where: { $0.id == sourceID }) {
            return source.name
        }
        return store.selectedCategory.displayName
    }

    var body: some View {
        let actionIconSize: CGFloat = isUltraCompactBar ? 28 : 30
        let barSpacing: CGFloat = isUltraCompactBar ? 5 : (isCompactBar ? 6 : 10)

        HStack(spacing: barSpacing) {
            Button {
                store.isSidebarVisible.toggle()
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AnimaPalette.textPrimary(scheme))
            }
            .buttonStyle(AnimaIconButtonStyle(size: 32))
            .animaGlassSurface(cornerRadius: AnimaRadius.pill)
            .accessibilityLabel(store.isSidebarVisible ? "Hide sidebar" : "Show sidebar")
            .help("Toggle Sidebar (⌘⌥S)")

            if store.isSidebarVisible {
                if !isUltraCompactBar {
                    activeFilterBreadcrumb
                }
            } else if isUltraCompactBar {
                ultraCompactCategoryMenu
            } else {
                compactCategoryPills
            }

            Spacer(minLength: isUltraCompactBar ? 0 : AnimaSpacing.xxs)

            // Flexible Search Pill
            HStack(spacing: isUltraCompactBar ? 5 : 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AnimaPalette.textMuted(scheme))
                    .accessibilityHidden(true)

                TextField("Search AI news…", text: $store.searchQuery)
                    .textFieldStyle(.plain)
                    .font(AnimaTypography.subheadline)
                    .foregroundStyle(AnimaPalette.textPrimary(scheme))
                    .focused($isSearchFocused)
                    .onExitCommand {
                        if !store.searchQuery.isEmpty {
                            store.searchQuery = ""
                        } else {
                            isSearchFocused = false
                        }
                    }
                    .frame(
                        minWidth: isUltraCompactBar ? 56 : (isCompactBar ? 80 : 110),
                        idealWidth: isUltraCompactBar ? 88 : (isCompactBar ? 130 : 180),
                        maxWidth: isUltraCompactBar ? 140 : (isCompactBar ? 180 : 250)
                    )
                    .accessibilityLabel("Search AI news")

                if !store.searchQuery.isEmpty {
                    Button {
                        store.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(AnimaPalette.textMuted(scheme))
                    }
                    .buttonStyle(AnimaIconButtonStyle(size: 28))
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, isUltraCompactBar ? AnimaSpacing.xs : (isCompactBar ? 10 : AnimaSpacing.sm))
            .padding(.vertical, 6)
            .animaGlassSurface(cornerRadius: AnimaRadius.pill, isHighlighted: isSearchFocused)
            .animation(AnimaMotion.resolved(AnimaMotion.hover, reduceMotion: motionReduced), value: isSearchFocused)

            // Offline Mac AI Feed Translation Pill
            Button {
                store.toggleFeedTranslation()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "character.bubble")
                        .font(.system(size: 11.5, weight: .semibold))
                        .accessibilityHidden(true)

                    if store.isFeedTranslationEnabled {
                        Text(store.translationLanguage.shortBadge)
                            .font(.system(.caption, weight: .semibold))
                            .fixedSize(horizontal: true, vertical: false)
                    } else if !isCompactBar {
                        Text("Translate")
                            .font(.system(.caption, weight: .semibold))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .foregroundStyle(
                    store.isFeedTranslationEnabled
                        ? (scheme == .dark ? AnimaPalette.accentGlow(scheme) : AnimaPalette.accentPrimary(scheme))
                        : AnimaPalette.textPrimary(scheme)
                )
                .padding(.horizontal, (isCompactBar && !store.isFeedTranslationEnabled) ? 8 : (isUltraCompactBar ? 9 : 11))
                .padding(.vertical, 6)
                .animaGlassSurface(
                    cornerRadius: AnimaRadius.pill,
                    tint: store.isFeedTranslationEnabled ? AnimaPalette.accentPrimary(scheme).opacity(0.24) : nil,
                    isHighlighted: store.isFeedTranslationEnabled
                )
                .contentShape(Capsule())
            }
            .buttonStyle(AnimaPressableButtonStyle())
            .accessibilityLabel(store.isFeedTranslationEnabled ? "Show original English headlines" : "Translate headlines on-device")
            .accessibilityAddTraits(store.isFeedTranslationEnabled ? .isSelected : [])
            .help("Translate Feed Offline (⌘⇧T)")

            // Action Cluster
            HStack(spacing: 2) {
                Menu {
                    ForEach(FeedSortOrder.allCases) { order in
                        Button {
                            store.sortOrder = order
                        } label: {
                            Label(
                                order.displayName,
                                systemImage: store.sortOrder == order ? "checkmark" : "arrow.up.arrow.down"
                            )
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 12.5, weight: .medium))
                        .frame(width: actionIconSize, height: 28)
                }
                .menuStyle(.borderlessButton)
                .frame(width: isUltraCompactBar ? 28 : 32, height: 28)
                .accessibilityLabel("Sort stories")
                .help("Sort Order")

                Button {
                    store.layoutMode = store.layoutMode == .magazine ? .list : .magazine
                } label: {
                    Image(systemName: store.layoutMode == .magazine ? "list.bullet" : "square.grid.2x2")
                        .font(.system(size: 12.5, weight: .medium))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(AnimaIconButtonStyle(size: actionIconSize))
                .accessibilityLabel(store.layoutMode == .magazine ? "Switch to editorial list view" : "Switch to magazine grid view")
                .help("Toggle Magazine / List Layout")

                Button {
                    store.cycleAppearance(currentScheme: scheme)
                } label: {
                    Image(systemName: scheme == .light ? "moon" : "sun.max")
                        .font(.system(size: 12.5, weight: .medium))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(AnimaIconButtonStyle(size: actionIconSize))
                .accessibilityLabel("Switch to \(scheme == .light ? "dark" : "light") mode")
                .help("Toggle Dark / Light Mode")

                Button {
                    Task { await store.refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12.5, weight: .semibold))
                        .symbolEffect(.rotate, isActive: store.isSyncing && !motionReduced)
                }
                .buttonStyle(AnimaIconButtonStyle(size: actionIconSize))
                .disabled(store.isSyncing)
                .accessibilityLabel(store.isSyncing ? "Refreshing RSS feeds" : "Refresh all RSS feeds")
                .help("Refresh All RSS Feeds (⌘R)")
            }
            .foregroundStyle(AnimaPalette.textPrimary(scheme))
            .padding(.horizontal, isUltraCompactBar ? 4 : 6)
            .padding(.vertical, 3)
            .animaGlassSurface(cornerRadius: AnimaRadius.pill)
            .layoutPriority(1)
        }
        .onChange(of: store.searchFocusRequestID) { _, _ in
            isSearchFocused = true
        }
        .onChange(of: isSearchFocused) { _, focused in
            store.isSearchFieldFocused = focused
        }
        .onDisappear {
            store.isSearchFieldFocused = false
        }
    }

    private var activeFilterBreadcrumb: some View {
        let isFiltered = store.selectedCategory != .all || store.selectedSourceID != nil
        return HStack(spacing: AnimaSpacing.xs) {
            Image(systemName: store.selectedSourceID != nil ? "dot.radiowaves.left.and.right" : store.selectedCategory.symbolName)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(store.selectedCategory.accentTextColor(for: scheme))
                .accessibilityHidden(true)

            Text(activeSectionTitle)
                .font(.system(.callout, weight: .semibold))
                .foregroundStyle(AnimaPalette.textPrimary(scheme))
                .lineLimit(1)
                .truncationMode(.tail)

            if isFiltered {
                Button {
                    store.selectFilter(category: .all, sourceID: nil)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(AnimaPalette.textMuted(scheme))
                }
                .buttonStyle(AnimaIconButtonStyle(size: 28))
                .accessibilityLabel("Reset active filter")
                .help("Show All Stories")
            }
        }
        .padding(.leading, AnimaSpacing.sm)
        .padding(.trailing, isFiltered ? 4 : AnimaSpacing.sm)
        .padding(.vertical, isFiltered ? 2 : 6)
        .frame(maxWidth: isCompactBar ? 150 : 240, alignment: .leading)
        .animaGlassSurface(cornerRadius: AnimaRadius.pill)
    }

    private var ultraCompactCategoryMenu: some View {
        Menu {
            ForEach(NewsCategory.allCases) { category in
                Button {
                    store.selectFilter(category: category, sourceID: nil)
                } label: {
                    Label(
                        category.displayName,
                        systemImage: (store.selectedCategory == category && store.selectedSourceID == nil)
                            ? "checkmark"
                            : category.symbolName
                    )
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: store.selectedCategory.symbolName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(store.selectedCategory.accentTextColor(for: scheme))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(AnimaPalette.textMuted(scheme))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .animaGlassSurface(cornerRadius: AnimaRadius.pill)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Select edition, current \(activeSectionTitle)")
        .help("Choose Edition")
    }

    private var compactCategoryPills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AnimaSpacing.xxs) {
                ForEach(NewsCategory.allCases) { category in
                    let isActive = store.selectedCategory == category && store.selectedSourceID == nil
                    Button {
                        store.selectFilter(category: category, sourceID: nil)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: category.symbolName)
                                .font(.system(size: 11, weight: .semibold))
                                .accessibilityHidden(true)
                            Text(category.shortName)
                                .font(.system(.caption, weight: isActive ? .semibold : .medium))
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(isActive ? AnimaPalette.textPrimary(scheme) : AnimaPalette.textSecondary(scheme))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background {
                            if isActive {
                                Capsule()
                                    .fill(category.accentColor.opacity(scheme == .dark ? 0.24 : 0.16))
                                    .matchedGeometryEffect(id: "activePill", in: pillNamespace)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(AnimaPressableButtonStyle())
                    .accessibilityLabel(category.displayName)
                    .accessibilityAddTraits(isActive ? .isSelected : [])
                }
            }
            .padding(AnimaSpacing.xxs)
            .animation(
                AnimaMotion.resolved(AnimaMotion.snappySpring, reduceMotion: motionReduced),
                value: "\(store.selectedCategory.rawValue)|\(store.selectedSourceID ?? "")"
            )
        }
        .frame(maxWidth: isCompactBar ? 200 : .infinity)
        .animaGlassSurface(cornerRadius: AnimaRadius.pill)
    }
}

// MARK: - Isolated Masthead (Reads AnimaClock for Live Date Updates)

private struct FeedMastheadView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.animaClock) private var clock
    @Environment(\.animaReduceMotion) private var motionReduced
    var store: NewsStore
    let reduceMotion: Bool

    private var activeSectionTitle: String {
        if let sourceID = store.selectedSourceID,
           let source = store.sources.first(where: { $0.id == sourceID }) {
            return source.name
        }
        return store.selectedCategory.displayName
    }

    var body: some View {
        let todayLabel = clock.now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()).uppercased()
        let isDefaultEdition = store.selectedCategory == .all && store.selectedSourceID == nil && store.searchQuery.isEmpty
        let mastheadTitle = isDefaultEdition ? "Today in AI" : activeSectionTitle

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: AnimaSpacing.sm) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(todayLabel)
                            .foregroundStyle(AnimaPalette.accentPrimary(scheme))
                        Text("·")
                        Text("\(store.filteredArticles.count) stories from \(store.enabledSources.count) publications")
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .animation(
                                AnimaMotion.resolved(AnimaMotion.snappySpring, reduceMotion: motionReduced),
                                value: store.filteredArticles.count
                            )
                    }
                    .font(AnimaTypography.kicker)
                    .tracking(0.6)
                    .foregroundStyle(AnimaPalette.textMuted(scheme))
                    .lineLimit(1)

                    Text(mastheadTitle)
                        .font(AnimaTypography.mastheadTitle)
                        .foregroundStyle(AnimaPalette.textPrimary(scheme))
                        .lineLimit(2)
                        .contentTransition(.opacity)
                        .accessibilityAddTraits(.isHeader)
                }

                Spacer(minLength: AnimaSpacing.xs)

                HStack(spacing: AnimaSpacing.xs) {
                    if let sourceID = store.selectedSourceID {
                        Button {
                            store.selectFilter(category: store.selectedCategory, sourceID: nil)
                        } label: {
                            Text("Clear Source")
                                .font(AnimaTypography.caption)
                                .foregroundStyle(AnimaPalette.accentPrimary(scheme))
                                .padding(.horizontal, AnimaSpacing.sm)
                                .padding(.vertical, 6)
                                .animaGlassSurface(cornerRadius: AnimaRadius.pill)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(AnimaPressableButtonStyle())
                        .id("clear-\(sourceID)")
                    }

                    if store.unreadCountInFiltered > 0 {
                        Button {
                            store.markAllAsRead()
                        } label: {
                            Text("Mark All Read")
                                .font(AnimaTypography.caption)
                                .foregroundStyle(AnimaPalette.textSecondary(scheme))
                                .padding(.horizontal, AnimaSpacing.sm)
                                .padding(.vertical, 6)
                                .animaGlassSurface(cornerRadius: AnimaRadius.pill)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(AnimaPressableButtonStyle())
                    }
                }
            }

            // Newspaper-style double rule under the masthead
            VStack(spacing: 2) {
                Rectangle()
                    .fill(AnimaPalette.textPrimary(scheme).opacity(0.85))
                    .frame(height: 1.25)
                Rectangle()
                    .fill(AnimaPalette.divider(scheme))
                    .frame(height: 0.75)
            }
        }
    }
}

// MARK: - Isolated Bottom Sync & Undo Overlay

private struct FeedBottomOverlay: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.animaReduceMotion) private var motionReduced
    var store: NewsStore
    let reduceMotion: Bool

    var body: some View {
        VStack(spacing: AnimaSpacing.xs) {
            if store.showMarkAllReadUndoToast {
                markAllReadUndoToast
                    .transition(.move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.96)))
            }

            FloatingSyncPill(
                isSyncing: store.isSyncing && !store.isColdStartLoading,
                completedCount: store.completedSourceCount,
                totalCount: store.totalSourceCount,
                activeSourceName: store.activeSourceName,
                newStoriesCount: store.newStoriesToastCount,
                isTranslatingFeed: store.isTranslatingFeed,
                translationCompleted: store.feedTranslationCompleted,
                translationTotal: store.feedTranslationTotal,
                targetLanguageBadge: store.translationLanguage.shortBadge,
                reduceMotion: true
            )
            .allowsHitTesting(false)
        }
        .padding(.bottom, 18)
        .animation(
            AnimaMotion.resolved(AnimaMotion.fluidSpring, reduceMotion: motionReduced),
            value: store.isSyncing || store.isTranslatingFeed || store.newStoriesToastCount != nil
        )
    }

    private var markAllReadUndoToast: some View {
        HStack(spacing: AnimaSpacing.sm) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AnimaPalette.statusSuccess(scheme))
                .accessibilityHidden(true)

            Text("Marked stories as read")
                .font(.system(.callout, weight: .semibold))
                .foregroundStyle(AnimaPalette.textPrimary(scheme))

            Button {
                store.undoMarkAllAsRead()
            } label: {
                Text("Undo")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundStyle(AnimaPalette.accentButtonForeground(scheme))
                    .padding(.horizontal, AnimaSpacing.sm)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(AnimaPalette.accentButtonFill(scheme)))
                    .contentShape(Capsule())
            }
            .buttonStyle(AnimaPressableButtonStyle())

            Button {
                store.dismissMarkAllReadUndoToast()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AnimaPalette.textMuted(scheme))
            }
            .buttonStyle(AnimaIconButtonStyle(size: 28))
            .accessibilityLabel("Dismiss notification")
        }
        .padding(.leading, 14)
        .padding(.trailing, AnimaSpacing.xs)
        .padding(.vertical, 7)
        .animaGlassSurface(cornerRadius: AnimaRadius.pill)
    }
}

// MARK: - Isolated Cold-Start Overlay

private struct FeedColdStartOverlay: View {
    @Environment(\.colorScheme) private var scheme
    var store: NewsStore
    let reduceMotion: Bool

    @Environment(\.animaReduceMotion) private var motionReduced

    var body: some View {
        let isVisible = store.isColdStartLoading && store.articles.isEmpty
        // Animate only the overlay; the feed content underneath appears without animation.
        ZStack {
            if isVisible {
                overlay
            }
        }
        .animation(AnimaMotion.resolved(AnimaMotion.editorialSpring, reduceMotion: motionReduced), value: isVisible)
    }

    private var overlay: some View {
        Color.black.opacity(scheme == .dark ? 0.35 : 0.14)
            .ignoresSafeArea()
            .overlay {
                LaunchAuroraView(
                    completedCount: store.completedSourceCount,
                    totalCount: store.totalSourceCount,
                    activeSourceName: store.activeSourceName,
                    reduceMotion: true
                )
            }
            .transition(.opacity)
    }
}
