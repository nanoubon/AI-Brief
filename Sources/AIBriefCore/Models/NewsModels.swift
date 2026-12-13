import Foundation

public enum NewsCategory: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case all
    case modelsAndLabs
    case research
    case industry
    case devOpenSource
    case saved

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .all: return "All Stories"
        case .modelsAndLabs: return "Models & Labs"
        case .research: return "Research"
        case .industry: return "Industry"
        case .devOpenSource: return "Dev & Open Source"
        case .saved: return "Saved"
        }
    }

    public var shortName: String {
        switch self {
        case .all: return "All"
        case .modelsAndLabs: return "Models"
        case .research: return "Research"
        case .industry: return "Industry"
        case .devOpenSource: return "Dev & OSS"
        case .saved: return "Saved"
        }
    }

    public var symbolName: String {
        switch self {
        case .all: return "sparkles"
        case .modelsAndLabs: return "cpu"
        case .research: return "doc.text.magnifyingglass"
        case .industry: return "globe.americas"
        case .devOpenSource: return "chevron.left.forwardslash.chevron.right"
        case .saved: return "bookmark"
        }
    }

    public var accentHex: String {
        switch self {
        case .all: return "#7484FF"
        case .modelsAndLabs: return "#7484FF"
        case .research: return "#A78BFA"
        case .industry: return "#38BDF8"
        case .devOpenSource: return "#34D399"
        case .saved: return "#FBBF24"
        }
    }

    public static var feedCategories: [NewsCategory] {
        [.modelsAndLabs, .research, .industry, .devOpenSource]
    }
}

public enum FeedFormat: String, Codable, Hashable, Sendable {
    case rss
    case atom
}

public struct NewsSource: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public var name: String
    public var feedURL: URL
    public var homepageURL: URL
    public var format: FeedFormat
    public var category: NewsCategory
    public var isEnabled: Bool
    public var isCustom: Bool
    public var brandHex: String

    public init(
        id: String,
        name: String,
        feedURL: URL,
        homepageURL: URL,
        format: FeedFormat,
        category: NewsCategory,
        isEnabled: Bool = true,
        isCustom: Bool = false,
        brandHex: String = "#7484FF"
    ) {
        self.id = id
        self.name = name
        self.feedURL = feedURL
        self.homepageURL = homepageURL
        self.format = format
        self.category = category
        self.isEnabled = isEnabled
        self.isCustom = isCustom
        self.brandHex = brandHex
    }
}

public struct NewsArticle: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public var title: String
    public var summary: String
    public var rawHTMLContent: String?
    public var link: URL
    public var imageURL: URL?
    public var author: String?
    public var publishedAt: Date
    public var sourceID: String
    public var sourceName: String
    public var category: NewsCategory
    public var tags: [String]
    public var estimatedReadMinutes: Int

    public init(
        id: String? = nil,
        title: String,
        summary: String,
        rawHTMLContent: String? = nil,
        link: URL,
        imageURL: URL? = nil,
        author: String? = nil,
        publishedAt: Date,
        sourceID: String,
        sourceName: String,
        category: NewsCategory,
        tags: [String] = [],
        estimatedReadMinutes: Int? = nil
    ) {
        self.id = id ?? HTMLUtilities.stableArticleID(for: link)
        self.title = title
        self.summary = summary
        self.rawHTMLContent = rawHTMLContent
        self.link = link
        self.imageURL = imageURL
        self.author = author
        self.publishedAt = publishedAt
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.category = category
        self.tags = tags
        if let estimatedReadMinutes {
            self.estimatedReadMinutes = max(1, estimatedReadMinutes)
        } else {
            let wordCount = max(title.split(separator: " ").count + summary.split(separator: " ").count, 40)
            self.estimatedReadMinutes = max(1, Int(ceil(Double(wordCount) / 180.0)))
        }
    }
}

public enum ReaderBlock: Codable, Hashable, Sendable, Identifiable {
    case heading(id: String, level: Int, text: String)
    case paragraph(id: String, text: String)
    case quote(id: String, text: String)
    case code(id: String, text: String)
    case bulletList(id: String, items: [String])
    case image(id: String, url: URL, caption: String?)

    public var id: String {
        switch self {
        case .heading(let id, _, _): return id
        case .paragraph(let id, _): return id
        case .quote(let id, _): return id
        case .code(let id, _): return id
        case .bulletList(let id, _): return id
        case .image(let id, _, _): return id
        }
    }

    public var isTranslatable: Bool {
        switch self {
        case .code: return false
        case .image(_, _, let caption): return caption.map { !$0.isEmpty } ?? false
        case .heading, .paragraph, .quote, .bulletList: return true
        }
    }
}

public struct ReaderDocument: Codable, Hashable, Sendable {
    public let url: URL
    public let title: String
    public let byline: String?
    public let heroImageURL: URL?
    public let blocks: [ReaderBlock]
    public let wordCount: Int
    public let estimatedReadMinutes: Int
    public let extractionSucceeded: Bool

    public init(
        url: URL,
        title: String,
        byline: String? = nil,
        heroImageURL: URL? = nil,
        blocks: [ReaderBlock],
        wordCount: Int,
        estimatedReadMinutes: Int,
        extractionSucceeded: Bool
    ) {
        self.url = url
        self.title = title
        self.byline = byline
        self.heroImageURL = heroImageURL
        self.blocks = blocks
        self.wordCount = wordCount
        self.estimatedReadMinutes = max(1, estimatedReadMinutes)
        self.extractionSucceeded = extractionSucceeded
    }
}

public enum FeedSyncEvent: Sendable {
    case sourceStarted(sourceID: String, sourceName: String)
    case sourceCompleted(sourceID: String, sourceName: String, articles: [NewsArticle])
    case sourceFailed(sourceID: String, sourceName: String, message: String)
    case finished
}
