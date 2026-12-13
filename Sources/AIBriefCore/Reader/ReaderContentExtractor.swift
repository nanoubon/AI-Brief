import Foundation
import OSLog

public actor ReaderContentExtractor {
    private static let logger = Logger(subsystem: "com.aibrief.core", category: "ReaderContentExtractor")
    private static let maxHTMLBytes = 2 * 1024 * 1024
    private static let maxCachedDocuments = 50

    private let session: URLSession
    private var cache: [String: ReaderDocument] = [:]
    private var cacheOrder: [String] = []

    public init(timeoutInterval: TimeInterval = 10) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeoutInterval
        config.timeoutIntervalForResource = timeoutInterval * 1.5
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
        ]
        self.session = URLSession(configuration: config)
    }

    private func storeCached(_ document: ReaderDocument, for articleID: String) {
        if cache[articleID] == nil {
            cacheOrder.append(articleID)
        }
        cache[articleID] = document
        while cacheOrder.count > Self.maxCachedDocuments {
            let evicted = cacheOrder.removeFirst()
            cache.removeValue(forKey: evicted)
        }
    }

    public func loadDocument(for article: NewsArticle) async -> ReaderDocument {
        if let cached = cache[article.id] {
            return cached
        }

        if HTMLUtilities.isWebURL(article.link) {
            do {
                let (bytes, response) = try await session.bytes(from: article.link)
                if let http = response as? HTTPURLResponse,
                   (200...299).contains(http.statusCode),
                   Self.isExtractableContentType(http.mimeType) {
                    var data = Data()
                    data.reserveCapacity(65_536)
                    for try await byte in bytes {
                        if Task.isCancelled { break }
                        data.append(byte)
                        if data.count >= Self.maxHTMLBytes {
                            break
                        }
                    }

                    if !Task.isCancelled, !data.isEmpty {
                        let html = String(decoding: data, as: UTF8.self)
                        let extracted = Self.extract(html: html, url: article.link, fallbackArticle: article)
                        if extracted.extractionSucceeded {
                            storeCached(extracted, for: article.id)
                            return extracted
                        }
                    }
                }
            } catch {
                if !(error is CancellationError) {
                    Self.logger.debug("Reader download failed for \(article.link.host ?? "unknown", privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
        }

        guard !Task.isCancelled else {
            return Self.fallbackDocument(for: article)
        }

        if let rawHTML = article.rawHTMLContent, !rawHTML.isEmpty {
            let fromFeed = Self.extract(html: "<article>\(rawHTML)</article>", url: article.link, fallbackArticle: article)
            if fromFeed.extractionSucceeded {
                storeCached(fromFeed, for: article.id)
                return fromFeed
            }
        }

        // Not cached: the next open retries the download (it may have failed only because we were offline).
        return Self.fallbackDocument(for: article)
    }

    private static func isExtractableContentType(_ mimeType: String?) -> Bool {
        guard let mime = mimeType?.lowercased(), !mime.isEmpty else { return true }
        return mime.contains("html") || mime.contains("xml") || mime.hasPrefix("text/")
    }

    public static func fallbackDocument(for article: NewsArticle) -> ReaderDocument {
        let summaryText = article.summary.isEmpty
            ? "This article's full prose could not be extracted into Reader Mode. Switch to Full Web above to read the original page seamlessly."
            : article.summary
        let words = summaryText.split(separator: " ").count
        return ReaderDocument(
            url: article.link,
            title: article.title,
            byline: article.author,
            heroImageURL: article.imageURL,
            blocks: [.paragraph(id: "fallback-0", text: summaryText)],
            wordCount: words,
            estimatedReadMinutes: article.estimatedReadMinutes,
            extractionSucceeded: false
        )
    }

    public static func extract(
        html: String,
        url: URL,
        fallbackArticle: NewsArticle? = nil
    ) -> ReaderDocument {
        let metadata = MetadataEnricher.extractMetadata(fromHTML: html, baseURL: url)
        let title = extractTitle(from: html) ?? fallbackArticle?.title ?? url.host ?? "Article"
        let heroImage = fallbackArticle?.imageURL ?? metadata.imageURL

        var working = removeNoiseTags(from: html)
        if let articleRegion = extractPrimaryContainer(from: working) {
            working = articleRegion
        }

        let blocks = parseBlocks(from: working, baseURL: url, heroURL: heroImage)
        let proseWords = blocks.reduce(0) { partial, block in
            switch block {
            case .heading(_, _, let text), .paragraph(_, let text), .quote(_, let text):
                return partial + text.split(separator: " ").count
            case .bulletList(_, let items):
                return partial + items.reduce(0) { $0 + $1.split(separator: " ").count }
            case .code(_, let text):
                return partial + text.split(separator: " ").count
            case .image:
                return partial
            }
        }

        let proseChars = blocks.reduce(0) { partial, block in
            switch block {
            case .paragraph(_, let text), .quote(_, let text):
                return partial + text.count
            case .bulletList(_, let items):
                return partial + items.reduce(0) { $0 + $1.count }
            default:
                return partial
            }
        }

        let succeeded = proseChars >= 180 && blocks.count >= 2
        let readMinutes = max(1, Int(ceil(Double(max(proseWords, 80)) / 220.0)))

        return ReaderDocument(
            url: url,
            title: title,
            byline: fallbackArticle?.author,
            heroImageURL: heroImage,
            blocks: blocks,
            wordCount: proseWords,
            estimatedReadMinutes: readMinutes,
            extractionSucceeded: succeeded
        )
    }

    // Compiled once; constant patterns, so `try!` can only fail on a typo caught by the tests.
    private static let titleRegexes: [NSRegularExpression] = [
        #"<meta[^>]+?property\s*=\s*["']og:title["'][^>]+?content\s*=\s*["']([^"']+)["']"#,
        #"<meta[^>]+?content\s*=\s*["']([^"']+)["'][^>]+?property\s*=\s*["']og:title["']"#,
        #"<h1[^>]*>([\s\S]*?)</h1>"#,
        #"<title[^>]*>([\s\S]*?)</title>"#
    ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    private static let noiseTagRegexes: [NSRegularExpression] = [
        "script", "style", "noscript", "svg", "nav", "header",
        "footer", "aside", "form", "button", "dialog", "iframe"
    ].map { tag in
        try! NSRegularExpression(pattern: "<\(tag)\\b[^>]*>[\\s\\S]*?</\(tag)>", options: [.caseInsensitive])
    }
    private static let commentRegex = try! NSRegularExpression(pattern: #"<!--[\s\S]*?-->"#)
    private static let blockRegex = try! NSRegularExpression(
        pattern: #"<(h[1-6]|p|blockquote|pre|ul|ol|figure|img)\b([^>]*)>([\s\S]*?)</\1>|<img\b([^>]*)/?>"#,
        options: [.caseInsensitive]
    )
    private static let liRegex = try! NSRegularExpression(pattern: #"<li\b[^>]*>([\s\S]*?)</li>"#, options: [.caseInsensitive])
    private static let figcaptionRegex = try! NSRegularExpression(
        pattern: #"<figcaption[^>]*>([\s\S]*?)</figcaption>"#, options: [.caseInsensitive]
    )
    private static let inlineTagRegex = try! NSRegularExpression(pattern: #"<[^>]+>"#)

    private static let containerTagRegexes: [String: NSRegularExpression] = [
        "article": try! NSRegularExpression(pattern: #"</?article\b[^>]*>"#, options: [.caseInsensitive]),
        "main": try! NSRegularExpression(pattern: #"</?main\b[^>]*>"#, options: [.caseInsensitive])
    ]

    private static func extractTitle(from html: String) -> String? {
        let nsHTML = html as NSString
        let range = NSRange(location: 0, length: nsHTML.length)
        for regex in titleRegexes {
            if let match = regex.firstMatch(in: html, range: range),
               match.numberOfRanges > 1 {
                let raw = nsHTML.substring(with: match.range(at: 1))
                let cleaned = HTMLUtilities.stripHTMLTags(raw)
                if cleaned.count >= 4 {
                    return cleaned
                }
            }
        }
        return nil
    }

    private static func removeNoiseTags(from html: String) -> String {
        var result = html
        for regex in noiseTagRegexes {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(location: 0, length: (result as NSString).length),
                withTemplate: " "
            )
        }
        result = commentRegex.stringByReplacingMatches(
            in: result,
            range: NSRange(location: 0, length: (result as NSString).length),
            withTemplate: ""
        )
        return result
    }

    /// Finds the largest balanced `<article>...</article>` or `<main>...</main>` span,
    /// properly handling nested tags of the same kind without truncating early.
    private static func extractPrimaryContainer(from html: String) -> String? {
        let nsHTML = html as NSString
        let fullRange = NSRange(location: 0, length: nsHTML.length)

        for tag in ["article", "main"] {
            guard let regex = containerTagRegexes[tag] else { continue }
            let matches = regex.matches(in: html, range: fullRange)
            guard !matches.isEmpty else { continue }

            var bestInnerRange: NSRange?
            var depth = 0
            var openInnerStart: Int?

            for match in matches {
                let token = nsHTML.substring(with: match.range)
                let isClosing = token.hasPrefix("</")
                if !isClosing {
                    if depth == 0 {
                        openInnerStart = match.range.location + match.range.length
                    }
                    depth += 1
                } else if depth > 0 {
                    depth -= 1
                    if depth == 0, let start = openInnerStart {
                        let length = match.range.location - start
                        if length > 200, length > (bestInnerRange?.length ?? 0) {
                            bestInnerRange = NSRange(location: start, length: length)
                        }
                        openInnerStart = nil
                    }
                }
            }

            if let bestInnerRange {
                return nsHTML.substring(with: bestInnerRange)
            }
        }
        return nil
    }

    private static func parseBlocks(from html: String, baseURL: URL, heroURL: URL?) -> [ReaderBlock] {
        let nsHTML = html as NSString
        let matches = blockRegex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))

        var blocks: [ReaderBlock] = []
        var seenText: Set<String> = []
        var idx = 0

        for match in matches {
            let tagRange = match.range(at: 1)
            let attrsRange = match.range(at: 2)
            let innerRange = match.range(at: 3)
            let standaloneImgAttrsRange = match.range(at: 4)

            if standaloneImgAttrsRange.location != NSNotFound {
                let attrs = nsHTML.substring(with: standaloneImgAttrsRange)
                if let imgBlock = buildImageBlock(fromTagAttrs: attrs, baseURL: baseURL, heroURL: heroURL, idx: idx) {
                    blocks.append(imgBlock)
                    idx += 1
                }
                continue
            }

            guard tagRange.location != NSNotFound else { continue }
            let tag = nsHTML.substring(with: tagRange).lowercased()
            let innerHTML = innerRange.location != NSNotFound ? nsHTML.substring(with: innerRange) : ""

            switch tag {
            case "h1", "h2", "h3", "h4", "h5", "h6":
                let text = HTMLUtilities.stripHTMLTags(innerHTML)
                let rawLevel = Int(String(tag.dropFirst())) ?? 2
                let level = min(max(rawLevel, 1), 3)
                guard text.count >= 3, !isBoilerplateNoise(text), seenText.insert(text).inserted else { continue }
                blocks.append(.heading(id: "b-\(idx)", level: level, text: text))
                idx += 1

            case "p":
                let text = HTMLUtilities.stripHTMLTags(innerHTML)
                if text.count >= 6, !isBoilerplateNoise(text), seenText.insert(text).inserted {
                    blocks.append(.paragraph(id: "b-\(idx)", text: text))
                    idx += 1
                } else if let imgURL = HTMLUtilities.extractFirstImageURL(fromHTML: innerHTML, baseURL: baseURL),
                          imgURL != heroURL {
                    blocks.append(.image(id: "b-\(idx)", url: imgURL, caption: nil))
                    idx += 1
                }

            case "blockquote":
                let text = HTMLUtilities.stripHTMLTags(innerHTML)
                guard text.count >= 12, seenText.insert(text).inserted else { continue }
                blocks.append(.quote(id: "b-\(idx)", text: text))
                idx += 1

            case "pre":
                let stripped = inlineTagRegex.stringByReplacingMatches(
                    in: innerHTML,
                    range: NSRange(location: 0, length: (innerHTML as NSString).length),
                    withTemplate: ""
                )
                let code = HTMLUtilities.unescapeHTML(stripped).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !code.isEmpty else { continue }
                blocks.append(.code(id: "b-\(idx)", text: code))
                idx += 1

            case "ul", "ol":
                let nsInner = innerHTML as NSString
                let liMatches = liRegex.matches(in: innerHTML, range: NSRange(location: 0, length: nsInner.length))
                let items = liMatches
                    .map { HTMLUtilities.stripHTMLTags(nsInner.substring(with: $0.range(at: 1))) }
                    .filter { $0.count >= 4 && !isBoilerplateNoise($0) }
                if !items.isEmpty {
                    blocks.append(.bulletList(id: "b-\(idx)", items: items))
                    idx += 1
                }

            case "figure":
                if let imgURL = HTMLUtilities.extractFirstImageURL(fromHTML: innerHTML, baseURL: baseURL),
                   imgURL != heroURL {
                    var caption: String?
                    if let capMatch = figcaptionRegex.firstMatch(in: innerHTML, range: NSRange(location: 0, length: (innerHTML as NSString).length)) {
                        let rawCap = (innerHTML as NSString).substring(with: capMatch.range(at: 1))
                        let cleanedCap = HTMLUtilities.stripHTMLTags(rawCap)
                        if !cleanedCap.isEmpty { caption = cleanedCap }
                    }
                    blocks.append(.image(id: "b-\(idx)", url: imgURL, caption: caption))
                    idx += 1
                }

            case "img":
                let attrs = attrsRange.location != NSNotFound ? nsHTML.substring(with: attrsRange) : ""
                if let imgBlock = buildImageBlock(fromTagAttrs: attrs, baseURL: baseURL, heroURL: heroURL, idx: idx) {
                    blocks.append(imgBlock)
                    idx += 1
                }

            default:
                break
            }
        }

        return blocks
    }

    private static func buildImageBlock(fromTagAttrs attrs: String, baseURL: URL, heroURL: URL?, idx: Int) -> ReaderBlock? {
        let syntheticTag = "<img \(attrs)>"
        guard let imgURL = HTMLUtilities.extractFirstImageURL(fromHTML: syntheticTag, baseURL: baseURL),
              imgURL != heroURL else {
            return nil
        }
        return .image(id: "b-\(idx)", url: imgURL, caption: nil)
    }

    private static func isBoilerplateNoise(_ text: String) -> Bool {
        let lower = text.lowercased()
        let noisePhrases = [
            "accept cookies", "cookie policy", "privacy policy",
            "subscribe now", "sign up for our newsletter",
            "all rights reserved", "advertisement"
        ]
        return noisePhrases.contains { lower.contains($0) } && text.count < 140
    }
}
