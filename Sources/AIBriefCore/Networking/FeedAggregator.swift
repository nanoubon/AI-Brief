import Foundation

public enum FeedAggregatorError: Error, LocalizedError, Sendable {
    case invalidResponse
    case httpStatus(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Invalid network response from RSS server."
        case .httpStatus(let code): return "HTTP \(code) returned by feed server."
        }
    }
}

public actor FeedAggregator {
    private let session: URLSession

    public init(timeoutInterval: TimeInterval = 10) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeoutInterval
        config.timeoutIntervalForResource = timeoutInterval * 1.5
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = [
            "User-Agent": "AIBrief/1.0 (macOS; RSS Reader)",
            "Accept": "application/rss+xml, application/atom+xml, application/xml, text/xml, */*"
        ]
        self.session = URLSession(configuration: config)
    }

    public func streamArticles(from sources: [NewsSource]) -> AsyncStream<FeedSyncEvent> {
        let enabledSources = sources.filter(\.isEnabled)
        return AsyncStream { continuation in
            let task = Task {
                await withTaskGroup(of: (NewsSource, Result<[NewsArticle], Error>).self) { group in
                    for source in enabledSources {
                        continuation.yield(.sourceStarted(sourceID: source.id, sourceName: source.name))
                        group.addTask {
                            do {
                                let articles = try await self.fetchFeed(source: source)
                                return (source, .success(articles))
                            } catch {
                                return (source, .failure(error))
                            }
                        }
                    }

                    for await (source, result) in group {
                        switch result {
                        case .success(let articles):
                            continuation.yield(.sourceCompleted(
                                sourceID: source.id,
                                sourceName: source.name,
                                articles: articles
                            ))
                        case .failure(let error):
                            continuation.yield(.sourceFailed(
                                sourceID: source.id,
                                sourceName: source.name,
                                message: error.localizedDescription
                            ))
                        }
                    }
                }

                continuation.yield(.finished)
                continuation.finish()
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public func fetchFeed(source: NewsSource) async throws -> [NewsArticle] {
        let (data, response) = try await session.data(from: source.feedURL)
        guard let http = response as? HTTPURLResponse else {
            throw FeedAggregatorError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw FeedAggregatorError.httpStatus(http.statusCode)
        }
        return try FeedParser.parse(data: data, source: source)
    }

    public func validateCustomFeed(url: URL) async throws -> (title: String, format: FeedFormat, sampleCount: Int) {
        let probeSource = NewsSource(
            id: "probe-\(HTMLUtilities.fnv1a64Hex(url.absoluteString))",
            name: url.host ?? "Custom RSS",
            feedURL: url,
            homepageURL: URL(string: "\(url.scheme ?? "https")://\(url.host ?? "")") ?? url,
            format: .rss,
            category: .industry,
            isCustom: true
        )
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse else {
            throw FeedAggregatorError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw FeedAggregatorError.httpStatus(http.statusCode)
        }
        let parsed = try FeedParser.parseWithMetadata(data: data, source: probeSource)
        guard !parsed.articles.isEmpty else {
            throw FeedParserError.emptyFeed
        }
        return (parsed.title, parsed.format, parsed.articles.count)
    }

    public static func deduplicateAndSort(_ articles: [NewsArticle]) -> [NewsArticle] {
        var byID: [String: NewsArticle] = [:]
        var byNormalizedTitle: [String: String] = [:]

        for article in articles {
            let normTitle = article.title.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .joined()

            let existingID = byID[article.id] != nil ? article.id : byNormalizedTitle[normTitle]
            if let existingID, let existing = byID[existingID] {
                if richnessScore(article) > richnessScore(existing) {
                    // Store the winner under its own ID so two entries can never share an ID.
                    byID[existingID] = nil
                    byID[article.id] = article
                    for (title, id) in byNormalizedTitle where id == existingID {
                        byNormalizedTitle[title] = article.id
                    }
                    if !normTitle.isEmpty { byNormalizedTitle[normTitle] = article.id }
                }
            } else {
                byID[article.id] = article
                if !normTitle.isEmpty {
                    byNormalizedTitle[normTitle] = article.id
                }
            }
        }

        return byID.values.sorted { lhs, rhs in
            if lhs.publishedAt != rhs.publishedAt {
                return lhs.publishedAt > rhs.publishedAt
            }
            return lhs.title < rhs.title
        }
    }

    /// Drops articles from sources that are off or removed, then dedupes and sorts.
    public static func merge(_ articles: [NewsArticle], keepingSourceIDs sourceIDs: Set<String>) -> [NewsArticle] {
        deduplicateAndSort(articles.filter { sourceIDs.contains($0.sourceID) })
    }

    private static func richnessScore(_ article: NewsArticle) -> Int {
        var score = 0
        if article.imageURL != nil { score += 100 }
        score += min(article.summary.count, 300)
        if article.author != nil { score += 10 }
        return score
    }
}
