import Foundation
import AppKit
import SwiftUI
import AIBriefCore

@MainActor
@Observable
public final class NewsStore {
    private enum PrefKeys {
        static let appearance = "anima.appearance"
        static let layoutMode = "anima.layoutMode"
        static let sortOrder = "anima.sortOrder"
        static let readerFontSize = "anima.readerFontSize"
        static let reduceMotionOverride = "anima.reduceMotionOverride"
        static let isSidebarVisible = "anima.isSidebarVisible"
        static let readerPaneWidth = "anima.readerPaneWidth"
        static let translationLanguage = "anima.translationLanguage"
        static let translationEngine = "anima.translationEngine"
    }

    private enum Limits {
        static let maxStoredReadIDs = 2_000
        static let maxCardTranslations = 400
        static let maxReaderTranslations = 30
    }

    // MARK: - Core Data
    public private(set) var articles: [NewsArticle] = [] {
        didSet { recomputeDerivedState() }
    }
    public private(set) var sources: [NewsSource] = DefaultSources.all {
        didSet { recomputeSourceBrandMap() }
    }
    public private(set) var bookmarkedIDs: Set<String> = [] {
        didSet { recomputeDerivedState() }
    }
    public private(set) var bookmarkedArticles: [String: NewsArticle] = [:]
    public private(set) var readIDs: Set<String> = [] {
        didSet { recomputeUnreadCount() }
    }

    // MARK: - Navigation & Filter Preferences (Persisted)
    public var selectedCategory: NewsCategory = .all {
        didSet {
            guard !isBatchUpdatingFilter, selectedCategory != oldValue else { return }
            recomputeDerivedState()
            if isFeedTranslationEnabled {
                translateVisibleFeedCards()
            }
        }
    }
    public var selectedSourceID: String? = nil {
        didSet {
            guard !isBatchUpdatingFilter, selectedSourceID != oldValue else { return }
            recomputeDerivedState()
            if isFeedTranslationEnabled {
                translateVisibleFeedCards()
            }
        }
    }
    public var searchQuery: String = "" {
        didSet {
            guard !isBatchUpdatingFilter, searchQuery != oldValue else { return }
            recomputeDerivedState()
            scheduleSearchFeedTranslation()
        }
    }

    public var sortOrder: FeedSortOrder {
        didSet {
            UserDefaults.standard.set(sortOrder.rawValue, forKey: PrefKeys.sortOrder)
            recomputeDerivedState()
        }
    }
    public var layoutMode: FeedLayoutMode {
        didSet {
            UserDefaults.standard.set(layoutMode.rawValue, forKey: PrefKeys.layoutMode)
            recomputeDerivedState()
        }
    }
    public var appearance: AppAppearance {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: PrefKeys.appearance) }
    }
    public var readerFontSize: CGFloat {
        didSet { UserDefaults.standard.set(Double(readerFontSize), forKey: PrefKeys.readerFontSize) }
    }
    public var reduceMotionOverride: Bool {
        didSet { UserDefaults.standard.set(reduceMotionOverride, forKey: PrefKeys.reduceMotionOverride) }
    }
    public var isSidebarVisible: Bool {
        didSet { UserDefaults.standard.set(isSidebarVisible, forKey: PrefKeys.isSidebarVisible) }
    }
    public var readerPaneWidth: CGFloat {
        didSet {
            let clamped = min(max(readerPaneWidth, 440), 780)
            if clamped != readerPaneWidth {
                readerPaneWidth = clamped
            }
        }
    }
    public var translationLanguage: TranslationTargetLanguage {
        didSet { UserDefaults.standard.set(translationLanguage.rawValue, forKey: PrefKeys.translationLanguage) }
    }
    public var translationEngine: OfflineTranslationEngine {
        didSet {
            UserDefaults.standard.set(translationEngine.rawValue, forKey: PrefKeys.translationEngine)
            guard translationEngine != oldValue else { return }
            if isFeedTranslationEnabled {
                translateVisibleFeedCards()
            }
            refreshReaderTranslationForCurrentSettings()
        }
    }

    // MARK: - Reader, Focus & Sheets
    public var selectedArticle: NewsArticle? = nil
    public var readerDisplayMode: ReaderDisplayMode = .reader
    public var readerDocument: ReaderDocument? = nil
    public var isLoadingReader: Bool = false
    public var isShowingSettings: Bool = false
    public var settingsInitialTab: SettingsTab = .appearance
    public var searchFocusRequestID: Int = 0
    public var isSearchFieldFocused: Bool = false

    // MARK: - Offline AI Translation State
    public var isFeedTranslationEnabled: Bool = false
    public private(set) var cardTranslations: [String: ArticleCardTranslation] = [:]
    public private(set) var isTranslatingFeed: Bool = false
    public private(set) var feedTranslationCompleted: Int = 0
    public private(set) var feedTranslationTotal: Int = 0
    public var feedTranslationError: String? = nil

    public private(set) var readerTranslations: [String: ReaderTranslation] = [:]
    public var isShowingTranslatedReader: Bool = false
    public private(set) var isTranslatingReader: Bool = false
    public private(set) var readerTranslationCompleted: Int = 0
    public private(set) var readerTranslationTotal: Int = 0
    public private(set) var readerTranslationEngineLabel: String = ""
    public var readerTranslationError: String? = nil

    public private(set) var offlineEngineStatus: OfflineEngineStatus? = nil
    public var needsLanguagePackDownload: TranslationTargetLanguage? = nil

    // MARK: - Sync & Loading Telemetry
    public var isColdStartLoading: Bool = false
    public var isSyncing: Bool = false
    public var completedSourceCount: Int = 0
    public var totalSourceCount: Int = 0
    public var activeSourceName: String = ""
    public var lastSyncedAt: Date? = nil
    public var newStoriesToastCount: Int? = nil
    public private(set) var showMarkAllReadUndoToast: Bool = false
    public var sourceErrors: [String: String] = [:]

    // MARK: - Services
    private let aggregator = FeedAggregator()
    private let enricher = MetadataEnricher()
    private let readerExtractor = ReaderContentExtractor()
    private let translationService = OfflineTranslationService()
    private let store = LocalStore()

    private var hasBootstrapped = false
    private var isBatchUpdatingFilter = false
    private var refreshGeneration: Int = 0
    private var refreshTask: Task<Void, Never>?
    private var sourceChangeRefreshTask: Task<Void, Never>?
    private var readerTask: Task<Void, Never>?
    private var readerTranslationTask: Task<Void, Never>?
    private var feedTranslationTask: Task<Void, Never>?
    private var searchDebounceTask: Task<Void, Never>?
    private var toastDismissTask: Task<Void, Never>?
    private var markAllReadUndoIDs: Set<String> = []
    private var undoToastDismissTask: Task<Void, Never>?

    // Serialized persistence queues so rapid edits never write stale snapshots out of order.
    private var bookmarksSaveTask: Task<Void, Never>?
    private var readIDsSaveTask: Task<Void, Never>?
    private var sourcesSaveTask: Task<Void, Never>?

    private var cardTranslationOrder: [String] = []
    private var readerTranslationOrder: [String] = []

    public init() {
        let defaults = UserDefaults.standard
        self.appearance = defaults.string(forKey: PrefKeys.appearance).flatMap(AppAppearance.init(rawValue:)) ?? .dark
        self.layoutMode = defaults.string(forKey: PrefKeys.layoutMode).flatMap(FeedLayoutMode.init(rawValue:)) ?? .magazine
        self.sortOrder = defaults.string(forKey: PrefKeys.sortOrder).flatMap(FeedSortOrder.init(rawValue:)) ?? .latest
        let storedFont = defaults.double(forKey: PrefKeys.readerFontSize)
        self.readerFontSize = storedFont >= 14 ? CGFloat(storedFont) : 17
        self.reduceMotionOverride = defaults.bool(forKey: PrefKeys.reduceMotionOverride)
        self.isSidebarVisible = defaults.object(forKey: PrefKeys.isSidebarVisible) == nil
            ? true
            : defaults.bool(forKey: PrefKeys.isSidebarVisible)
        let storedWidth = defaults.double(forKey: PrefKeys.readerPaneWidth)
        self.readerPaneWidth = storedWidth >= 440 ? min(max(CGFloat(storedWidth), 440), 780) : 560
        self.translationLanguage = defaults.string(forKey: PrefKeys.translationLanguage)
            .flatMap(TranslationTargetLanguage.init(rawValue:)) ?? .thai
        self.translationEngine = defaults.string(forKey: PrefKeys.translationEngine)
            .flatMap(OfflineTranslationEngine.init(rawValue:)) ?? .auto
    }

    public var preferredColorScheme: ColorScheme? {
        appearance.colorScheme
    }

    public var enabledSources: [NewsSource] {
        sources.filter(\.isEnabled)
    }

    public var activeSectionTitle: String {
        if let sourceID = selectedSourceID,
           let source = sources.first(where: { $0.id == sourceID }) {
            return source.name
        }
        return selectedCategory.displayName
    }

    // MARK: - Memoized Derived Collections (O(1) View Reads)
    public private(set) var filteredArticles: [NewsArticle] = []
    public private(set) var unreadCountInFiltered: Int = 0
    public private(set) var shouldShowHeroSpotlight: Bool = false
    public private(set) var heroArticle: NewsArticle? = nil
    public private(set) var secondaryFeatureArticles: [NewsArticle] = []
    public private(set) var frontierLabHighlights: [NewsArticle] = []
    public private(set) var gridArticles: [NewsArticle] = []
    public private(set) var sourceBrandMap: [String: String] = Dictionary(
        DefaultSources.all.map { ($0.id, $0.brandHex) },
        uniquingKeysWith: { first, _ in first }
    )
    private var categoryCounts: [NewsCategory: Int] = [:]
    private var sourceCounts: [String: Int] = [:]

    /// System "Reduce motion" or the in-app override.
    public var isMotionReduced: Bool {
        reduceMotionOverride || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func performAnimated(_ animation: Animation, _ body: () -> Void) {
        if let resolved = AnimaMotion.resolved(animation, reduceMotion: isMotionReduced) {
            withAnimation(resolved, body)
        } else {
            body()
        }
    }

    private func recomputeSourceBrandMap() {
        sourceBrandMap = Dictionary(
            sources.map { ($0.id, $0.brandHex) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private func recomputeUnreadCount() {
        unreadCountInFiltered = filteredArticles.reduce(0) { total, article in
            total + (readIDs.contains(article.id) ? 0 : 1)
        }
    }

    private static func allStoriesCap(forSourceID sourceID: String) -> Int {
        sourceID == "arxiv-cs-ai" ? 14 : 25
    }

    private static func isOrderedLatest(_ lhs: NewsArticle, _ rhs: NewsArticle) -> Bool {
        if lhs.publishedAt != rhs.publishedAt {
            return lhs.publishedAt > rhs.publishedAt
        }
        if lhs.title != rhs.title {
            return lhs.title < rhs.title
        }
        return lhs.id < rhs.id
    }

    private func recomputeDerivedState() {
        // 1. Update O(1) sidebar counters
        var catCounts: [NewsCategory: Int] = [
            .saved: bookmarkedIDs.count
        ]
        var srcCounts: [String: Int] = [:]
        for article in articles {
            catCounts[article.category, default: 0] += 1
            srcCounts[article.sourceID, default: 0] += 1
        }
        // Match the balanced All Stories pool cap so the sidebar badge matches the masthead story count.
        catCounts[.all] = srcCounts.reduce(0) { total, entry in
            total + min(entry.value, Self.allStoriesCap(forSourceID: entry.key))
        }
        categoryCounts = catCounts
        sourceCounts = srcCounts

        // 2. Build filtered pool
        var pool: [NewsArticle]
        if selectedCategory == .saved {
            let liveByID = Dictionary(
                articles.map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            var saved: [NewsArticle] = []
            for id in bookmarkedIDs {
                if let live = liveByID[id] {
                    saved.append(live)
                } else if let archived = bookmarkedArticles[id] {
                    saved.append(archived)
                }
            }
            pool = saved
        } else {
            pool = articles
            if selectedCategory != .all {
                pool = pool.filter { $0.category == selectedCategory }
            }
        }

        if let sourceID = selectedSourceID {
            pool = pool.filter { $0.sourceID == sourceID }
        }

        let trimmedSearch = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSearch.isEmpty {
            let needle = trimmedSearch.lowercased()
            pool = pool.filter { article in
                let translated = cardTranslation(for: article)
                return article.title.lowercased().contains(needle)
                    || article.summary.lowercased().contains(needle)
                    || (translated?.translatedTitle.lowercased().contains(needle) ?? false)
                    || (translated?.translatedSummary.lowercased().contains(needle) ?? false)
                    || article.sourceName.lowercased().contains(needle)
                    || (article.author?.lowercased().contains(needle) ?? false)
                    || article.tags.contains { $0.lowercased().contains(needle) }
            }
        }

        switch sortOrder {
        case .latest:
            pool.sort(by: Self.isOrderedLatest)
        case .labsFirst:
            pool.sort { lhs, rhs in
                let lhsLab = lhs.category == .modelsAndLabs
                let rhsLab = rhs.category == .modelsAndLabs
                if lhsLab != rhsLab { return lhsLab }
                return Self.isOrderedLatest(lhs, rhs)
            }
        }

        // Balance All Stories edition so high-volume research feeds (e.g. arXiv 210 items)
        // don't drown out editorial blogs/labs. All items remain visible in Research & source filter.
        if selectedCategory == .all && selectedSourceID == nil && trimmedSearch.isEmpty {
            var perSourceCounts: [String: Int] = [:]
            pool = pool.filter { article in
                let cap = Self.allStoriesCap(forSourceID: article.sourceID)
                let current = perSourceCounts[article.sourceID, default: 0]
                guard current < cap else { return false }
                perSourceCounts[article.sourceID] = current + 1
                return true
            }
        }

        filteredArticles = pool
        recomputeUnreadCount()

        // 3. Compute Bento layout slices
        let showSpotlight = layoutMode == .magazine
            && trimmedSearch.isEmpty
            && selectedCategory != .saved
            && !pool.isEmpty

        if showSpotlight {
            let hero: NewsArticle?
            if selectedCategory == .all && selectedSourceID == nil,
               let freshWithImage = pool.prefix(15).first(where: { $0.imageURL != nil }) {
                hero = freshWithImage
            } else {
                hero = pool.first
            }

            heroArticle = hero
            shouldShowHeroSpotlight = (hero != nil)

            if let hero {
                let withoutHero = pool.filter { $0.id != hero.id }
                let duo = withoutHero.count >= 2 ? Array(withoutHero.prefix(2)) : []
                secondaryFeatureArticles = duo

                var excluded = Set<String>([hero.id])
                for item in duo { excluded.insert(item.id) }

                if selectedCategory == .all && selectedSourceID == nil {
                    let labSources: Set<String> = [
                        "openai-news", "google-deepmind", "google-ai-blog", "huggingface-blog", "nvidia-ai"
                    ]
                    frontierLabHighlights = Array(
                        articles
                            .filter { labSources.contains($0.sourceID) && !excluded.contains($0.id) }
                            .sorted(by: Self.isOrderedLatest)
                            .prefix(6)
                    )
                } else {
                    frontierLabHighlights = []
                }

                gridArticles = pool.filter { !excluded.contains($0.id) }
            } else {
                secondaryFeatureArticles = []
                frontierLabHighlights = []
                gridArticles = pool
            }
        } else {
            shouldShowHeroSpotlight = false
            heroArticle = nil
            secondaryFeatureArticles = []
            frontierLabHighlights = []
            gridArticles = pool
        }
    }

    public func persistReaderPaneWidth() {
        UserDefaults.standard.set(Double(readerPaneWidth), forKey: PrefKeys.readerPaneWidth)
    }

    public func adjustReaderPaneWidth(by delta: CGFloat, maxWidth: CGFloat = 780) {
        let upper = max(440, min(780, maxWidth))
        let clamped = min(max(readerPaneWidth + delta, 440), upper)
        performAnimated(AnimaMotion.snappySpring) {
            readerPaneWidth = clamped
        }
        persistReaderPaneWidth()
    }

    public func resetReaderPaneWidth() {
        performAnimated(AnimaMotion.snappySpring) {
            readerPaneWidth = 560
        }
        persistReaderPaneWidth()
    }

    public static func sourceMonogram(for sourceName: String) -> String {
        let lower = sourceName.lowercased()
        if lower.contains("openai") { return "OA" }
        if lower.contains("deepmind") { return "DM" }
        if lower.contains("google ai") { return "GA" }
        if lower.contains("hugging face") { return "HF" }
        if lower.contains("simon") { return "SW" }
        if lower.contains("nvidia") { return "NV" }
        if lower.contains("techcrunch") { return "TC" }
        if lower.contains("verge") { return "VG" }
        if lower.contains("ars technica") { return "AT" }
        if lower.contains("mit") { return "MT" }
        if lower.contains("arxiv") { return "αX" }
        let words = sourceName.split(separator: " ").prefix(2)
        let letters = words.compactMap { $0.first }.map { String($0).uppercased() }.joined()
        return letters.isEmpty ? "AI" : letters
    }

    public func count(for category: NewsCategory) -> Int {
        categoryCounts[category, default: 0]
    }

    public func count(forSourceID sourceID: String) -> Int {
        sourceCounts[sourceID, default: 0]
    }

    public func isBookmarked(_ article: NewsArticle) -> Bool {
        bookmarkedIDs.contains(article.id)
    }

    public func isRead(_ article: NewsArticle) -> Bool {
        readIDs.contains(article.id)
    }

    // MARK: - Filter Selection

    public func selectFilter(category: NewsCategory, sourceID: String? = nil) {
        guard selectedCategory != category || selectedSourceID != sourceID else { return }
        isBatchUpdatingFilter = true
        selectedCategory = category
        selectedSourceID = sourceID
        isBatchUpdatingFilter = false

        recomputeDerivedState()
        if isFeedTranslationEnabled {
            translateVisibleFeedCards()
        }
    }

    private func scheduleSearchFeedTranslation() {
        searchDebounceTask?.cancel()
        guard isFeedTranslationEnabled else { return }
        searchDebounceTask = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, self.isFeedTranslationEnabled else { return }
            self.translateVisibleFeedCards()
        }
    }

    // MARK: - Translation Helpers

    private func translationKey(
        articleID: String,
        language: TranslationTargetLanguage,
        engine: OfflineTranslationEngine
    ) -> String {
        "\(articleID)::\(language.rawValue)::\(engine.rawValue)"
    }

    private func storeCardTranslation(_ card: ArticleCardTranslation, forKey key: String) {
        if cardTranslations[key] == nil {
            cardTranslationOrder.append(key)
        }
        cardTranslations[key] = card
        while cardTranslationOrder.count > Limits.maxCardTranslations {
            let oldest = cardTranslationOrder.removeFirst()
            cardTranslations.removeValue(forKey: oldest)
        }
    }

    private func storeReaderTranslation(_ translation: ReaderTranslation, forKey key: String) {
        if readerTranslations[key] == nil {
            readerTranslationOrder.append(key)
        }
        readerTranslations[key] = translation
        while readerTranslationOrder.count > Limits.maxReaderTranslations {
            let oldest = readerTranslationOrder.removeFirst()
            readerTranslations.removeValue(forKey: oldest)
        }
    }

    public func cardTranslation(for article: NewsArticle) -> ArticleCardTranslation? {
        guard isFeedTranslationEnabled else { return nil }
        let key = translationKey(articleID: article.id, language: translationLanguage, engine: translationEngine)
        return cardTranslations[key]
    }

    public func activeReaderTranslation(for article: NewsArticle) -> ReaderTranslation? {
        guard isShowingTranslatedReader else { return nil }
        let key = translationKey(articleID: article.id, language: translationLanguage, engine: translationEngine)
        return readerTranslations[key]
    }

    // MARK: - Lifecycle & Sync

    public func bootstrap() async {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true

        async let loadedArticles = store.loadCachedArticles()
        async let loadedBookmarks = store.loadBookmarks()
        async let loadedReadIDs = store.loadReadIDs()
        async let loadedSources = store.loadSources()
        async let engineStatus = translationService.checkAvailability(for: translationLanguage)

        let (cached, bookmarks, reads, savedSources, status) = await (
            loadedArticles, loadedBookmarks, loadedReadIDs, loadedSources, engineStatus
        )

        self.sources = savedSources
        self.bookmarkedArticles = bookmarks.savedArticles
        self.bookmarkedIDs = bookmarks.bookmarkedIDs
        self.readIDs = reads
        self.offlineEngineStatus = status

        if !cached.isEmpty {
            let sanitized = Self.sanitizeArticleImages(cached)
            let enabledIDs = Set(savedSources.filter(\.isEnabled).map(\.id))
            self.articles = FeedAggregator.merge(sanitized, keepingSourceIDs: enabledIDs)
            self.isColdStartLoading = false
        } else {
            self.isColdStartLoading = true
        }

        await refreshAll()
    }

    public func refreshOfflineEngineStatus() async {
        offlineEngineStatus = await translationService.checkAvailability(for: translationLanguage)
    }

    public func refreshAll() async {
        refreshGeneration += 1
        let generation = refreshGeneration

        refreshTask?.cancel()
        toastDismissTask?.cancel()
        newStoriesToastCount = nil

        let activeSources = sources.filter(\.isEnabled)
        sourceErrors = [:]
        // Drop articles of sources that were turned off or removed; the refresh merges onto what remains.
        let enabledIDs = Set(activeSources.map(\.id))
        let kept = FeedAggregator.merge(articles, keepingSourceIDs: enabledIDs)
        if kept.count != articles.count {
            articles = kept
        }
        guard !activeSources.isEmpty else {
            isColdStartLoading = false
            isSyncing = false
            return
        }

        let previousIDs = Set(articles.map(\.id))
        var stagedArticles: [NewsArticle] = articles

        isSyncing = true
        completedSourceCount = 0
        totalSourceCount = activeSources.count
        activeSourceName = activeSources.first?.name ?? ""

        let task = Task {
            let stream = await aggregator.streamArticles(from: activeSources)
            for await event in stream {
                if Task.isCancelled || self.refreshGeneration != generation { break }
                switch event {
                case .sourceStarted(_, let name):
                    if activeSourceName.isEmpty {
                        activeSourceName = name
                    }
                case .sourceCompleted(_, let name, let fetched):
                    completedSourceCount += 1
                    activeSourceName = name
                    stagedArticles.append(contentsOf: fetched)
                    // Only commit early during cold start to eliminate 11x grid layout thrashing
                    if self.articles.isEmpty && stagedArticles.count >= 8 {
                        let early = Self.sanitizeArticleImages(FeedAggregator.merge(stagedArticles, keepingSourceIDs: enabledIDs))
                        self.articles = early
                        self.isColdStartLoading = false
                    }
                case .sourceFailed(let sourceID, let name, let message):
                    completedSourceCount += 1
                    activeSourceName = name
                    sourceErrors[sourceID] = message
                case .finished:
                    break
                }
            }

            guard !Task.isCancelled, self.refreshGeneration == generation else { return }

            let finalMerged = Self.sanitizeArticleImages(FeedAggregator.merge(stagedArticles, keepingSourceIDs: enabledIDs))
            self.articles = finalMerged
            self.isColdStartLoading = false
            self.isSyncing = false
            self.lastSyncedAt = Date()

            let addedCount = finalMerged.filter { !previousIDs.contains($0.id) }.count
            if !previousIDs.isEmpty && addedCount > 0 {
                showNewStoriesToast(addedCount)
            }

            await store.saveCachedArticles(finalMerged)
            guard !Task.isCancelled, self.refreshGeneration == generation else { return }

            await enrichVisibleArticles(generation: generation)
            guard !Task.isCancelled, self.refreshGeneration == generation else { return }

            if isFeedTranslationEnabled {
                translateVisibleFeedCards()
            }
        }
        refreshTask = task
        await task.value
    }

    private static func sanitizeArticleImages(_ articles: [NewsArticle]) -> [NewsArticle] {
        articles.map { article in
            guard let img = article.imageURL,
                  HTMLUtilities.isGenericLogoOrBadImageURL(img.absoluteString) else {
                return article
            }
            var copy = article
            copy.imageURL = nil
            return copy
        }
    }

    private func showNewStoriesToast(_ count: Int) {
        toastDismissTask?.cancel()
        performAnimated(AnimaMotion.snappySpring) {
            newStoriesToastCount = count
        }
        toastDismissTask = Task {
            try? await Task.sleep(for: .seconds(2.8))
            guard !Task.isCancelled else { return }
            performAnimated(AnimaMotion.exitEase) {
                newStoriesToastCount = nil
            }
        }
    }

    private func enrichVisibleArticles(generation: Int) async {
        let targets = Array(articles.prefix(24))
        let enriched = await enricher.enrich(articles: targets, maxConcurrent: 4)
        guard !Task.isCancelled, self.refreshGeneration == generation, !enriched.isEmpty else { return }

        let byID = Dictionary(
            enriched.map { ($0.articleID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var updated = articles
        var changed = false
        for idx in updated.indices {
            if let info = byID[updated[idx].id] {
                if updated[idx].imageURL == nil, let img = info.imageURL {
                    updated[idx].imageURL = img
                    changed = true
                }
                if updated[idx].summary.count < 40, let desc = info.summary {
                    updated[idx].summary = desc
                    changed = true
                }
            }
        }
        if changed {
            self.articles = updated
            await store.saveCachedArticles(updated)
        }
    }

    // MARK: - Offline AI Translation Actions

    public func toggleFeedTranslation() {
        feedTranslationError = nil
        performAnimated(AnimaMotion.snappySpring) {
            isFeedTranslationEnabled.toggle()
        }
        if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            recomputeDerivedState()
        }
        if isFeedTranslationEnabled {
            translateVisibleFeedCards()
        } else {
            searchDebounceTask?.cancel()
            feedTranslationTask?.cancel()
            isTranslatingFeed = false
        }
    }

    private func visibleArticlesForTranslation(limit: Int) -> [NewsArticle] {
        var ordered: [NewsArticle] = []
        var seen = Set<String>()

        func appendUnique(_ article: NewsArticle) {
            if seen.insert(article.id).inserted {
                ordered.append(article)
            }
        }

        if let hero = heroArticle {
            appendUnique(hero)
        }
        for item in secondaryFeatureArticles {
            appendUnique(item)
        }
        for item in frontierLabHighlights {
            appendUnique(item)
        }
        for item in gridArticles.prefix(limit) {
            appendUnique(item)
        }
        return ordered
    }

    public func translateVisibleFeedCards(limit: Int = 24) {
        feedTranslationTask?.cancel()
        feedTranslationError = nil
        let lang = translationLanguage
        let engine = translationEngine
        let effectiveLimit = max(24, limit)
        let visiblePool = visibleArticlesForTranslation(limit: effectiveLimit)
        let candidates = visiblePool.filter { article in
            cardTranslations[translationKey(articleID: article.id, language: lang, engine: engine)] == nil
        }
        guard !candidates.isEmpty else {
            isTranslatingFeed = false
            return
        }

        isTranslatingFeed = true
        feedTranslationCompleted = 0
        feedTranslationTotal = candidates.count

        feedTranslationTask = Task {
            let stream = await translationService.translateCardsStream(
                articles: candidates,
                target: lang,
                engine: engine
            )
            for await event in stream {
                if Task.isCancelled { break }
                switch event {
                case .started(let total):
                    self.feedTranslationTotal = total
                case .cardTranslated(let card, let completed, let total):
                    let key = self.translationKey(articleID: card.articleID, language: lang, engine: engine)
                    self.performAnimated(.easeInOut(duration: 0.22)) {
                        self.storeCardTranslation(card, forKey: key)
                        self.feedTranslationCompleted = completed
                        self.feedTranslationTotal = total
                    }
                    if !self.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.recomputeDerivedState()
                    }
                case .needsLanguageDownload:
                    self.isTranslatingFeed = false
                    self.isFeedTranslationEnabled = false
                    self.needsLanguagePackDownload = lang
                case .completed:
                    self.performAnimated(AnimaMotion.exitEase) {
                        self.isTranslatingFeed = false
                    }
                case .failed(let message):
                    self.feedTranslationError = message
                    self.performAnimated(AnimaMotion.exitEase) {
                        self.isTranslatingFeed = false
                    }
                }
            }
        }
    }

    public func toggleReaderTranslation() {
        guard let article = selectedArticle else { return }
        readerTranslationError = nil

        if isShowingTranslatedReader {
            readerTranslationTask?.cancel()
            isTranslatingReader = false
            performAnimated(AnimaMotion.snappySpring) {
                isShowingTranslatedReader = false
            }
            return
        }

        // Translating before the page loads would translate only the summary and mark it complete.
        guard readerDocument != nil else { return }

        performAnimated(AnimaMotion.snappySpring) {
            isShowingTranslatedReader = true
        }

        let key = translationKey(articleID: article.id, language: translationLanguage, engine: translationEngine)
        if let existing = readerTranslations[key], existing.isComplete {
            return
        }
        translateCurrentArticle()
    }

    public func translateCurrentArticle() {
        guard let article = selectedArticle, let doc = readerDocument else { return }
        let lang = translationLanguage
        let engine = translationEngine
        let key = translationKey(articleID: article.id, language: lang, engine: engine)

        readerTranslationTask?.cancel()
        readerTranslationError = nil
        isTranslatingReader = true
        readerTranslationCompleted = 0
        readerTranslationTotal = max(1, 1 + doc.blocks.count)
        readerTranslationEngineLabel = engine.shortName

        readerTranslationTask = Task {
            let stream = await translationService.translateReaderStream(
                article: article,
                document: doc,
                target: lang,
                engine: engine
            )
            for await event in stream {
                if Task.isCancelled || self.selectedArticle?.id != article.id { break }
                switch event {
                case .started(let totalSteps, let engineName):
                    self.readerTranslationTotal = totalSteps
                    self.readerTranslationEngineLabel = engineName
                case .titleTranslated(let title, let engineName):
                    self.readerTranslationCompleted += 1
                    self.readerTranslationEngineLabel = engineName
                    var current = self.readerTranslations[key] ?? ReaderTranslation(
                        articleID: article.id,
                        languageCode: lang.rawValue,
                        translatedTitle: title,
                        engineUsed: engineName,
                        isComplete: false
                    )
                    current.translatedTitle = title
                    current.engineUsed = engineName
                    self.performAnimated(.easeInOut(duration: 0.22)) {
                        self.storeReaderTranslation(current, forKey: key)
                    }
                case .blockTranslated(let blockID, let block, let completed, let total, let engineName):
                    self.readerTranslationCompleted = completed
                    self.readerTranslationTotal = total
                    self.readerTranslationEngineLabel = engineName
                    var current = self.readerTranslations[key] ?? ReaderTranslation(
                        articleID: article.id,
                        languageCode: lang.rawValue,
                        translatedTitle: article.title,
                        engineUsed: engineName,
                        isComplete: false
                    )
                    current.translatedBlocks[blockID] = block
                    current.engineUsed = engineName
                    self.performAnimated(.easeInOut(duration: 0.22)) {
                        self.storeReaderTranslation(current, forKey: key)
                    }
                case .completed(let engineName, let failedBlockCount):
                    if var current = self.readerTranslations[key] {
                        current.isComplete = (failedBlockCount == 0)
                        current.engineUsed = engineName
                        self.storeReaderTranslation(current, forKey: key)
                    }
                    if failedBlockCount > 0 {
                        let unit = failedBlockCount == 1 ? "section" : "sections"
                        self.readerTranslationError = "\(failedBlockCount) \(unit) couldn't be translated. Tap Translate to retry."
                    }
                    self.performAnimated(AnimaMotion.exitEase) {
                        self.isTranslatingReader = false
                        self.readerTranslationEngineLabel = engineName
                    }
                case .needsLanguageDownload:
                    self.isTranslatingReader = false
                    self.isShowingTranslatedReader = false
                    self.needsLanguagePackDownload = lang
                case .failed(let message):
                    self.isTranslatingReader = false
                    self.readerTranslationError = message
                }
            }
        }
    }

    private func refreshReaderTranslationForCurrentSettings() {
        readerTranslationTask?.cancel()
        isTranslatingReader = false
        readerTranslationError = nil

        if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            recomputeDerivedState()
        }

        if isShowingTranslatedReader, let article = selectedArticle {
            let key = translationKey(articleID: article.id, language: translationLanguage, engine: translationEngine)
            if readerTranslations[key]?.isComplete != true {
                translateCurrentArticle()
            }
        }
    }

    public func changeTranslationLanguage(_ lang: TranslationTargetLanguage) {
        guard translationLanguage != lang else { return }
        translationLanguage = lang
        Task { await refreshOfflineEngineStatus() }
        if isFeedTranslationEnabled {
            translateVisibleFeedCards()
        }
        refreshReaderTranslationForCurrentSettings()
    }

    public func requestLanguagePackDownload() {
        needsLanguagePackDownload = translationLanguage
    }

    public func finishLanguagePackDownload() async {
        needsLanguagePackDownload = nil
        await refreshOfflineEngineStatus()
    }

    // MARK: - Selection, Keyboard Nav & Reader

    public func requestSearchFocus() {
        searchFocusRequestID += 1
    }

    public func selectAdjacentArticle(offset: Int) {
        let items = filteredArticles
        guard !items.isEmpty else { return }
        guard let current = selectedArticle,
              let idx = items.firstIndex(where: { $0.id == current.id }) else {
            if let first = items.first {
                selectArticle(first)
            }
            return
        }
        let targetIdx = min(max(idx + offset, 0), items.count - 1)
        if targetIdx != idx {
            selectArticle(items[targetIdx])
        }
    }

    public func selectArticle(_ article: NewsArticle) {
        readerTranslationTask?.cancel()
        isTranslatingReader = false
        readerTranslationError = nil
        isShowingTranslatedReader = false

        // Opening the pane moves large surfaces, so it gets the softer spring; swapping stories stays snappy.
        performAnimated(selectedArticle == nil ? AnimaMotion.fluidSpring : AnimaMotion.snappySpring) {
            selectedArticle = article
        }

        if readIDs.insert(article.id).inserted {
            persistReadIDs()
        }

        readerTask?.cancel()
        readerDocument = nil
        isLoadingReader = true

        readerTask = Task {
            let doc = await readerExtractor.loadDocument(for: article)
            guard !Task.isCancelled, selectedArticle?.id == article.id else { return }
            self.performAnimated(AnimaMotion.editorialSpring) {
                self.readerDocument = doc
                self.isLoadingReader = false
            }
        }
    }

    public func closeReader() {
        readerTask?.cancel()
        readerTranslationTask?.cancel()
        isTranslatingReader = false
        isShowingTranslatedReader = false
        readerTranslationError = nil

        performAnimated(AnimaMotion.fluidSpring) {
            selectedArticle = nil
            readerDocument = nil
            isLoadingReader = false
        }
    }

    public func toggleBookmark(_ article: NewsArticle) {
        // Update bookmarkedArticles before bookmarkedIDs so bookmarkedIDs.didSet sees consistent state.
        if bookmarkedIDs.contains(article.id) {
            bookmarkedArticles.removeValue(forKey: article.id)
            bookmarkedIDs.remove(article.id)
        } else {
            bookmarkedArticles[article.id] = article
            bookmarkedIDs.insert(article.id)
        }
        enqueueBookmarksSave()
    }

    public func markAllAsRead() {
        let newlyMarked = Set(filteredArticles.map(\.id).filter { !readIDs.contains($0) })
        guard !newlyMarked.isEmpty else { return }

        readIDs.formUnion(newlyMarked)
        persistReadIDs()

        markAllReadUndoIDs = newlyMarked
        undoToastDismissTask?.cancel()
        performAnimated(AnimaMotion.snappySpring) {
            showMarkAllReadUndoToast = true
        }
        undoToastDismissTask = Task {
            try? await Task.sleep(for: .seconds(4.5))
            guard !Task.isCancelled else { return }
            self.performAnimated(AnimaMotion.exitEase) {
                self.showMarkAllReadUndoToast = false
            }
            self.markAllReadUndoIDs = []
        }
    }

    public func undoMarkAllAsRead() {
        undoToastDismissTask?.cancel()
        undoToastDismissTask = nil
        if !markAllReadUndoIDs.isEmpty {
            readIDs.subtract(markAllReadUndoIDs)
            persistReadIDs()
            markAllReadUndoIDs = []
        }
        performAnimated(AnimaMotion.exitEase) {
            showMarkAllReadUndoToast = false
        }
    }

    public func dismissMarkAllReadUndoToast() {
        undoToastDismissTask?.cancel()
        undoToastDismissTask = nil
        markAllReadUndoIDs = []
        performAnimated(AnimaMotion.exitEase) {
            showMarkAllReadUndoToast = false
        }
    }

    public func setArticleRead(_ article: NewsArticle, isRead: Bool) {
        if isRead {
            readIDs.insert(article.id)
        } else {
            readIDs.remove(article.id)
        }
        persistReadIDs()
    }

    /// Preserves read history across temporarily disabled sources while bounding total persisted entries.
    private func persistReadIDs() {
        if readIDs.count > Limits.maxStoredReadIDs {
            let activeIDs = Set(articles.map(\.id)).union(bookmarkedIDs)
            var bounded = readIDs.intersection(activeIDs)
            let remainingBudget = max(0, Limits.maxStoredReadIDs - bounded.count)
            if remainingBudget > 0 {
                for id in readIDs.subtracting(activeIDs).prefix(remainingBudget) {
                    bounded.insert(id)
                }
            }
            readIDs = bounded
        }
        enqueueReadIDsSave()
    }

    private func enqueueBookmarksSave() {
        let previous = bookmarksSaveTask
        bookmarksSaveTask = Task {
            await previous?.value
            let snapshot = BookmarkSnapshot(
                bookmarkedIDs: self.bookmarkedIDs,
                savedArticles: self.bookmarkedArticles
            )
            await self.store.saveBookmarks(snapshot)
        }
    }

    private func enqueueReadIDsSave() {
        let previous = readIDsSaveTask
        readIDsSaveTask = Task {
            await previous?.value
            let snapshot = self.readIDs
            await self.store.saveReadIDs(snapshot)
        }
    }

    private func enqueueSourcesSave() {
        let previous = sourcesSaveTask
        sourcesSaveTask = Task {
            await previous?.value
            let snapshot = self.sources
            await self.store.saveSources(snapshot)
        }
    }

    public func clearFilters() {
        performAnimated(AnimaMotion.snappySpring) {
            isBatchUpdatingFilter = true
            selectedCategory = .all
            selectedSourceID = nil
            searchQuery = ""
            isBatchUpdatingFilter = false
        }
        searchDebounceTask?.cancel()
        recomputeDerivedState()
        if isFeedTranslationEnabled {
            translateVisibleFeedCards()
        }
    }

    // MARK: - Sources Management

    private func scheduleRefreshAfterSourceChange() {
        sourceChangeRefreshTask?.cancel()
        sourceChangeRefreshTask = Task {
            await sourcesSaveTask?.value
            guard !Task.isCancelled else { return }
            await refreshAll()
        }
    }

    public func setSourceEnabled(_ sourceID: String, isEnabled: Bool) {
        guard let idx = sources.firstIndex(where: { $0.id == sourceID }),
              sources[idx].isEnabled != isEnabled else { return }
        sources[idx].isEnabled = isEnabled
        if !isEnabled && selectedSourceID == sourceID {
            selectedSourceID = nil
        }
        enqueueSourcesSave()
        scheduleRefreshAfterSourceChange()
    }

    public func addCustomSource(urlString: String, category: NewsCategory) async throws -> NewsSource {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw NSError(domain: "AIBrief", code: 1, userInfo: [NSLocalizedDescriptionKey: "Please enter a valid http:// or https:// RSS/Atom URL."])
        }

        let canonicalCandidate = HTMLUtilities.canonicalURL(url)
        if sources.contains(where: { HTMLUtilities.canonicalURL($0.feedURL) == canonicalCandidate }) {
            throw NSError(domain: "AIBrief", code: 2, userInfo: [NSLocalizedDescriptionKey: "This RSS feed is already in your sources list."])
        }

        let probe = try await aggregator.validateCustomFeed(url: url)
        let host = url.host ?? "Custom Feed"
        let homeURL = URL(string: "\(scheme)://\(host)") ?? url
        let normalizedCategory: NewsCategory = (category == .all || category == .saved) ? .industry : category
        let newSource = NewsSource(
            id: "custom-\(HTMLUtilities.fnv1a64Hex(url.absoluteString))",
            name: probe.title,
            feedURL: url,
            homepageURL: homeURL,
            format: probe.format,
            category: normalizedCategory,
            isEnabled: true,
            isCustom: true,
            brandHex: normalizedCategory.accentHex
        )

        sources.append(newSource)
        enqueueSourcesSave()
        sourceChangeRefreshTask?.cancel()
        await sourcesSaveTask?.value
        await refreshAll()
        return newSource
    }

    public func removeCustomSource(_ sourceID: String) {
        sources.removeAll { $0.id == sourceID && $0.isCustom }
        if selectedSourceID == sourceID {
            selectedSourceID = nil
        }
        enqueueSourcesSave()
        scheduleRefreshAfterSourceChange()
    }

    public func openSettings(tab: SettingsTab = .appearance) {
        settingsInitialTab = tab
        isShowingSettings = true
    }

    public func cycleAppearance(currentScheme: ColorScheme) {
        performAnimated(AnimaMotion.snappySpring) {
            appearance = currentScheme == .dark ? .light : .dark
        }
    }
}
