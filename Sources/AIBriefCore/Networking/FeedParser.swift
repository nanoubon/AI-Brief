import Foundation

public enum FeedParserError: Error, LocalizedError, Sendable {
    case invalidXML
    case emptyFeed

    public var errorDescription: String? {
        switch self {
        case .invalidXML: return "Unable to parse XML feed."
        case .emptyFeed: return "The feed contains no recognizable RSS or Atom entries."
        }
    }
}

public enum FeedParser {
    public struct ParsedFeedMetadata: Sendable {
        public let title: String
        public let format: FeedFormat
        public let articles: [NewsArticle]
    }

    public static func parse(data: Data, source: NewsSource) throws -> [NewsArticle] {
        try parseWithMetadata(data: data, source: source).articles
    }

    public static func parseWithMetadata(data: Data, source: NewsSource) throws -> ParsedFeedMetadata {
        let delegate = XMLFeedDelegate(source: source)
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.shouldReportNamespacePrefixes = false
        parser.delegate = delegate

        let ok = parser.parse()
        if !ok && delegate.articles.isEmpty {
            throw FeedParserError.invalidXML
        }

        let feedTitle = HTMLUtilities.collapseWhitespace(HTMLUtilities.unescapeHTML(delegate.feedTitle))
        return ParsedFeedMetadata(
            title: feedTitle.isEmpty ? source.name : feedTitle,
            format: delegate.detectedFormat ?? source.format,
            articles: delegate.articles
        )
    }

    public static func parseDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let date = try? isoFractionalStyle.parse(trimmed) {
            return date
        }
        if let date = try? isoStyle.parse(trimmed) {
            return date
        }
        for formatter in rfcFormatters {
            if let date = formatter.date(from: trimmed) {
                return date
            }
        }
        return nil
    }

    private static let isoFractionalStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let isoStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: false)

    // DateFormatter is thread-safe for read-only parsing once configured.
    private static let rfcFormatters: [DateFormatter] = [
        "EEE, dd MMM yyyy HH:mm:ss Z",
        "EEE, d MMM yyyy HH:mm:ss Z",
        "EEE, dd MMM yyyy HH:mm:ss zzz",
        "EEE, d MMM yyyy HH:mm:ss zzz",
        "dd MMM yyyy HH:mm:ss Z",
        "d MMM yyyy HH:mm:ss Z",
        "yyyy-MM-dd'T'HH:mm:ssZ",
        "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
        "yyyy-MM-dd HH:mm:ss Z",
        "yyyy-MM-dd"
    ].map { format in
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = format
        return f
    }
}

private final class XMLFeedDelegate: NSObject, XMLParserDelegate {
    private let source: NewsSource

    var detectedFormat: FeedFormat?
    var feedTitle: String = ""
    var articles: [NewsArticle] = []

    private var currentElementPath: [String] = []
    private var inItem = false
    private var isAtomEntry = false
    private var inAuthor = false
    private var inNestedSource = false
    private var pubDateIsFromUpdated = false

    private var itemTitle = ""
    private var itemLink = ""
    private var itemLinkPriority = 0
    private var itemGUID = ""
    private var itemDescription = ""
    private var itemContentEncoded = ""
    private var itemPubDate = ""
    private var itemAuthor = ""
    private var itemCategories: [String] = []
    private var itemImageURL: URL?

    private var characterBuffer = ""

    init(source: NewsSource) {
        self.source = source
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let lower = elementName.lowercased()
        currentElementPath.append(lower)
        characterBuffer = ""

        if lower == "rss" || lower == "channel" {
            if detectedFormat == nil { detectedFormat = .rss }
        } else if lower == "feed" {
            detectedFormat = .atom
        }

        if lower == "item" {
            resetItem(isAtom: false)
            detectedFormat = .rss
            return
        }

        if lower == "entry" {
            resetItem(isAtom: true)
            detectedFormat = .atom
            return
        }

        guard inItem else { return }

        // Atom <source> inside <entry> describes the original feed, not the entry itself.
        if isAtomEntry && lower == "source" {
            inNestedSource = true
            return
        }
        guard !inNestedSource else { return }

        if lower == "author" || lower == "dc:creator" {
            inAuthor = true
        }

        if isAtomEntry && lower == "link" {
            let rel = (attributeDict["rel"] ?? "alternate").lowercased()
            let href = attributeDict["href"] ?? ""
            let type = (attributeDict["type"] ?? "").lowercased()
            if !href.isEmpty {
                if rel == "enclosure" && type.hasPrefix("image/") && itemImageURL == nil {
                    itemImageURL = validatedImageURL(href)
                } else if rel == "alternate" {
                    // Prefer text/html alternate links over PDF/JSON alternates.
                    let priority: Int
                    if type.contains("html") {
                        priority = 3
                    } else if type.isEmpty {
                        priority = 2
                    } else {
                        priority = 1
                    }
                    if priority > itemLinkPriority {
                        itemLink = href
                        itemLinkPriority = priority
                    }
                }
            }
        }

        if isAtomEntry && lower == "category" {
            if let term = attributeDict["term"], !term.isEmpty {
                itemCategories.append(term)
            }
        }

        if lower == "enclosure" {
            let type = (attributeDict["type"] ?? "").lowercased()
            if let urlStr = attributeDict["url"],
               (type.isEmpty || type.hasPrefix("image/")),
               itemImageURL == nil {
                let pathWithoutQueryOrFragment = urlStr.lowercased().split(whereSeparator: { $0 == "?" || $0 == "#" }).first.map(String.init) ?? urlStr.lowercased()
                if type.hasPrefix("image/")
                    || pathWithoutQueryOrFragment.hasSuffix(".jpg")
                    || pathWithoutQueryOrFragment.hasSuffix(".jpeg")
                    || pathWithoutQueryOrFragment.hasSuffix(".png")
                    || pathWithoutQueryOrFragment.hasSuffix(".webp")
                    || pathWithoutQueryOrFragment.hasSuffix(".avif") {
                    itemImageURL = validatedImageURL(urlStr)
                }
            }
        }

        if lower == "media:content" || lower == "media:thumbnail" {
            let medium = (attributeDict["medium"] ?? "").lowercased()
            let type = (attributeDict["type"] ?? "").lowercased()
            if let urlStr = attributeDict["url"], itemImageURL == nil {
                if medium.isEmpty || medium == "image" || type.hasPrefix("image/") || lower == "media:thumbnail" {
                    itemImageURL = validatedImageURL(urlStr)
                }
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        characterBuffer += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let str = String(data: CDATABlock, encoding: .utf8) ?? String(data: CDATABlock, encoding: .isoLatin1) {
            characterBuffer += str
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let lower = elementName.lowercased()
        let value = characterBuffer.trimmingCharacters(in: .whitespacesAndNewlines)

        if !inItem {
            if lower == "title" && currentElementPath.count <= 3 && feedTitle.isEmpty {
                feedTitle = value
            }
            if !currentElementPath.isEmpty { currentElementPath.removeLast() }
            characterBuffer = ""
            return
        }

        if lower == "item" || lower == "entry" {
            finalizeCurrentItem()
            inItem = false
            inAuthor = false
            inNestedSource = false
            if !currentElementPath.isEmpty { currentElementPath.removeLast() }
            characterBuffer = ""
            return
        }

        if isAtomEntry && lower == "source" {
            inNestedSource = false
            if !currentElementPath.isEmpty { currentElementPath.removeLast() }
            characterBuffer = ""
            return
        }

        if inNestedSource {
            if !currentElementPath.isEmpty { currentElementPath.removeLast() }
            characterBuffer = ""
            return
        }

        switch lower {
        case "title":
            if itemTitle.isEmpty { itemTitle = value }
        case "link":
            if !isAtomEntry && itemLink.isEmpty && !value.isEmpty {
                itemLink = value
            }
        case "guid", "id":
            if itemGUID.isEmpty { itemGUID = value }
        case "description", "summary":
            if itemDescription.isEmpty { itemDescription = value }
        case "content:encoded", "content":
            if itemContentEncoded.isEmpty { itemContentEncoded = value }
        case "pubdate", "published", "dc:date":
            guard !value.isEmpty else { break }
            // A real publish date wins over an <updated> date seen earlier in the entry.
            if itemPubDate.isEmpty || pubDateIsFromUpdated {
                itemPubDate = value
                pubDateIsFromUpdated = false
            }
        case "updated":
            guard !value.isEmpty else { break }
            if itemPubDate.isEmpty {
                itemPubDate = value
                pubDateIsFromUpdated = true
            }
        case "name":
            if inAuthor && itemAuthor.isEmpty { itemAuthor = value }
        case "author", "dc:creator":
            if itemAuthor.isEmpty && !value.isEmpty {
                itemAuthor = value
            }
            inAuthor = false
        case "category":
            if !value.isEmpty { itemCategories.append(value) }
        default:
            break
        }

        if !currentElementPath.isEmpty { currentElementPath.removeLast() }
        characterBuffer = ""
    }

    private func validatedImageURL(_ raw: String) -> URL? {
        guard let resolved = HTMLUtilities.resolveURL(raw, relativeTo: source.homepageURL),
              HTMLUtilities.isWebURL(resolved),
              !HTMLUtilities.isGenericLogoOrBadImageURL(resolved.absoluteString) else {
            return nil
        }
        return resolved
    }

    private func resetItem(isAtom: Bool) {
        inItem = true
        isAtomEntry = isAtom
        inAuthor = false
        inNestedSource = false
        itemTitle = ""
        itemLink = ""
        itemLinkPriority = 0
        itemGUID = ""
        itemDescription = ""
        itemContentEncoded = ""
        itemPubDate = ""
        pubDateIsFromUpdated = false
        itemAuthor = ""
        itemCategories = []
        itemImageURL = nil
    }

    private func finalizeCurrentItem() {
        let cleanTitle = HTMLUtilities.collapseWhitespace(HTMLUtilities.unescapeHTML(itemTitle))
        guard !cleanTitle.isEmpty else { return }

        let linkCandidate = !itemLink.isEmpty ? itemLink : itemGUID
        // Only web links: a file:// or app:// link would be opened by "Open original".
        guard let resolvedLink = HTMLUtilities.resolveURL(linkCandidate, relativeTo: source.homepageURL),
              HTMLUtilities.isWebURL(resolvedLink) else {
            return
        }

        let htmlCandidate = !itemContentEncoded.isEmpty ? itemContentEncoded : itemDescription
        if itemImageURL == nil, !htmlCandidate.isEmpty {
            itemImageURL = HTMLUtilities.extractFirstImageURL(fromHTML: htmlCandidate, baseURL: resolvedLink)
        }
        if itemImageURL == nil, !itemContentEncoded.isEmpty, !itemDescription.isEmpty {
            itemImageURL = HTMLUtilities.extractFirstImageURL(fromHTML: itemDescription, baseURL: resolvedLink)
        }

        var plainSummary = HTMLUtilities.stripHTMLTags(!itemDescription.isEmpty ? itemDescription : itemContentEncoded)
        let host = resolvedLink.host?.lowercased() ?? ""
        if source.id == "arxiv-cs-ai" || host == "arxiv.org" || host.hasSuffix(".arxiv.org") {
            plainSummary = HTMLUtilities.cleanArxivDescription(plainSummary)
        }
        if plainSummary.count > 360 {
            let idx = plainSummary.index(plainSummary.startIndex, offsetBy: 357)
            plainSummary = String(plainSummary[..<idx]).trimmingCharacters(in: .whitespacesAndNewlines) + "\u{2026}"
        }

        let publishedDate = FeedParser.parseDate(itemPubDate) ?? Date()
        let cleanAuthor = HTMLUtilities.collapseWhitespace(HTMLUtilities.unescapeHTML(itemAuthor))
        let cleanTags = Array(
            Set(
                itemCategories
                    .map { HTMLUtilities.collapseWhitespace(HTMLUtilities.unescapeHTML($0)) }
                    .filter { !$0.isEmpty && $0.count <= 32 }
            )
        ).sorted().prefix(4)

        let rawContentWordCount = HTMLUtilities.stripHTMLTags(htmlCandidate).split(separator: " ").count
        let estRead = max(1, Int(ceil(Double(max(rawContentWordCount, 120)) / 220.0)))

        let article = NewsArticle(
            title: cleanTitle,
            summary: plainSummary,
            rawHTMLContent: htmlCandidate.isEmpty ? nil : htmlCandidate,
            link: resolvedLink,
            imageURL: itemImageURL,
            author: cleanAuthor.isEmpty ? nil : cleanAuthor,
            publishedAt: publishedDate,
            sourceID: source.id,
            sourceName: source.name,
            category: source.category,
            tags: Array(cleanTags),
            estimatedReadMinutes: estRead
        )
        articles.append(article)
    }
}
