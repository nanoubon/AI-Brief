import Foundation
import OSLog

public struct EnrichedMetadata: Sendable, Hashable {
    public let articleID: String
    public let imageURL: URL?
    public let summary: String?
}

public actor MetadataEnricher {
    private static let logger = Logger(subsystem: "com.aibrief.core", category: "MetadataEnricher")
    private static let maxPrefixBytes = 65_536

    private static let imageKeys = ["og:image", "og:image:secure_url", "twitter:image", "twitter:image:src"]
    private static let descKeys = ["og:description", "twitter:description", "description"]

    private static let compiledMetaPatterns: [String: [NSRegularExpression]] = {
        let allKeys = imageKeys + descKeys
        var result: [String: [NSRegularExpression]] = [:]
        for key in allKeys {
            let escapedKey = NSRegularExpression.escapedPattern(for: key)
            let rawPatterns = [
                #"<meta[^>]+?(?:property|name)\s*=\s*["']\#(escapedKey)["'][^>]+?content\s*=\s*["']([^"']+)["']"#,
                #"<meta[^>]+?content\s*=\s*["']([^"']+)["'][^>]+?(?:property|name)\s*=\s*["']\#(escapedKey)["']"#
            ]
            result[key] = rawPatterns.compactMap {
                try? NSRegularExpression(pattern: $0, options: [.caseInsensitive])
            }
        }
        return result
    }()

    private let session: URLSession
    private var completedIDs: Set<String> = []
    private var inFlightIDs: Set<String> = []
    private var cache: [String: EnrichedMetadata] = [:]

    public init(timeoutInterval: TimeInterval = 5) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeoutInterval
        config.timeoutIntervalForResource = timeoutInterval
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            "Accept": "text/html,application/xhtml+xml"
        ]
        self.session = URLSession(configuration: config)
    }

    public func enrich(articles: [NewsArticle], maxConcurrent: Int = 4) async -> [EnrichedMetadata] {
        var results: [EnrichedMetadata] = []
        var candidates: [NewsArticle] = []

        for article in articles {
            guard article.imageURL == nil || article.summary.count < 40 else { continue }
            if let cached = cache[article.id] {
                results.append(cached)
                continue
            }
            guard !completedIDs.contains(article.id), !inFlightIDs.contains(article.id) else { continue }
            inFlightIDs.insert(article.id)
            candidates.append(article)
        }

        guard !candidates.isEmpty else { return results }

        let limit = max(1, maxConcurrent)
        await withTaskGroup(of: (String, EnrichedMetadata?, Bool).self) { group in
            var iterator = candidates.makeIterator()
            for _ in 0..<limit {
                if let next = iterator.next() {
                    group.addTask { await self.fetchMetadata(for: next) }
                }
            }

            while let (articleID, metadata, shouldMarkComplete) = await group.next() {
                inFlightIDs.remove(articleID)
                if shouldMarkComplete {
                    completedIDs.insert(articleID)
                }
                if let metadata {
                    cache[articleID] = metadata
                    results.append(metadata)
                }
                if !Task.isCancelled, let next = iterator.next() {
                    group.addTask { await self.fetchMetadata(for: next) }
                }
            }
        }

        // Release any unscheduled candidates if cancelled mid-batch.
        for candidate in candidates where inFlightIDs.contains(candidate.id) {
            inFlightIDs.remove(candidate.id)
        }

        return results
    }

    private func fetchMetadata(for article: NewsArticle) async -> (String, EnrichedMetadata?, Bool) {
        guard HTMLUtilities.isWebURL(article.link) else {
            return (article.id, nil, true)
        }

        do {
            var request = URLRequest(url: article.link)
            request.setValue("bytes=0-\(Self.maxPrefixBytes - 1)", forHTTPHeaderField: "Range")
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else {
                return (article.id, nil, false)
            }
            guard (200...299).contains(http.statusCode) else {
                // Don't retry permanent client errors, but allow retrying transient 408, 429, and 5xx.
                let isPermanent = (400...499).contains(http.statusCode)
                    && http.statusCode != 408
                    && http.statusCode != 429
                return (article.id, nil, isPermanent)
            }

            var buffer = Data()
            buffer.reserveCapacity(min(Self.maxPrefixBytes, 16_384))
            for try await byte in bytes {
                if Task.isCancelled {
                    return (article.id, nil, false)
                }
                buffer.append(byte)
                if buffer.count >= Self.maxPrefixBytes {
                    break
                }
                // Stop reading once </head> is reached to avoid downloading full pages when Range is ignored.
                if buffer.count >= 7, byte == UInt8(ascii: ">"), Self.bufferEndsWithHeadClose(buffer) {
                    break
                }
            }

            // Lossy decode: the 64 KB cut can split a multi-byte character; only that one gets replaced.
            let html = String(decoding: buffer, as: UTF8.self)
            let parsed = Self.extractMetadata(fromHTML: html, baseURL: article.link)
            guard parsed.imageURL != nil || parsed.description != nil else {
                return (article.id, nil, true)
            }
            let enriched = EnrichedMetadata(
                articleID: article.id,
                imageURL: article.imageURL ?? parsed.imageURL,
                summary: article.summary.count < 40 ? parsed.description : nil
            )
            return (article.id, enriched, true)
        } catch {
            if !(error is CancellationError) {
                Self.logger.debug("Metadata fetch failed for \(article.link.host ?? "unknown", privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
            return (article.id, nil, false)
        }
    }

    private static func bufferEndsWithHeadClose(_ buffer: Data) -> Bool {
        guard buffer.count >= 7 else { return false }
        let tail = buffer.suffix(7)
        let ascii = String(decoding: tail, as: UTF8.self).lowercased()
        return ascii == "</head>"
    }

    public static func extractMetadata(fromHTML html: String, baseURL: URL) -> (imageURL: URL?, description: String?) {
        let headHTML: String
        if let headEnd = html.range(of: "</head>", options: .caseInsensitive) {
            headHTML = String(html[..<headEnd.upperBound])
        } else {
            headHTML = String(html.prefix(32_768))
        }

        var foundImage: URL?
        for key in imageKeys {
            if let raw = extractMetaContent(forKey: key, in: headHTML),
               let resolved = HTMLUtilities.resolveURL(raw, relativeTo: baseURL),
               HTMLUtilities.isWebURL(resolved),
               !HTMLUtilities.isGenericLogoOrBadImageURL(resolved.absoluteString) {
                foundImage = resolved
                break
            }
        }

        var foundDescription: String?
        for key in descKeys {
            if let raw = extractMetaContent(forKey: key, in: headHTML) {
                let cleaned = HTMLUtilities.collapseWhitespace(HTMLUtilities.unescapeHTML(raw))
                if cleaned.count >= 25 {
                    foundDescription = cleaned
                    break
                }
            }
        }

        return (foundImage, foundDescription)
    }

    private static func extractMetaContent(forKey key: String, in html: String) -> String? {
        guard let regexes = compiledMetaPatterns[key] else { return nil }
        let nsHTML = html as NSString
        let range = NSRange(location: 0, length: nsHTML.length)
        for regex in regexes {
            if let match = regex.firstMatch(in: html, range: range),
               match.numberOfRanges > 1 {
                return nsHTML.substring(with: match.range(at: 1))
            }
        }
        return nil
    }
}
