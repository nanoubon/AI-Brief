import Foundation

public enum TranslationTargetLanguage: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case thai = "th"
    case japanese = "ja"
    case chineseSimplified = "zh-Hans"
    case korean = "ko"
    case french = "fr"
    case german = "de"
    case spanish = "es"

    public var id: String { rawValue }

    public var localeLanguage: Locale.Language {
        Locale.Language(identifier: rawValue)
    }

    public var nativeName: String {
        switch self {
        case .thai: return "ไทย"
        case .japanese: return "日本語"
        case .chineseSimplified: return "简体中文"
        case .korean: return "한국어"
        case .french: return "Français"
        case .german: return "Deutsch"
        case .spanish: return "Español"
        }
    }

    public var englishName: String {
        switch self {
        case .thai: return "Thai"
        case .japanese: return "Japanese"
        case .chineseSimplified: return "Simplified Chinese"
        case .korean: return "Korean"
        case .french: return "French"
        case .german: return "German"
        case .spanish: return "Spanish"
        }
    }

    public var shortBadge: String {
        switch self {
        case .thai: return "TH"
        case .japanese: return "JA"
        case .chineseSimplified: return "ZH"
        case .korean: return "KO"
        case .french: return "FR"
        case .german: return "DE"
        case .spanish: return "ES"
        }
    }
}

public enum OfflineTranslationEngine: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case auto
    case appleIntelligence
    case appleTranslation

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "Auto (Apple Intelligence + Translation)"
        case .appleIntelligence: return "Apple Intelligence (On-Device LLM)"
        case .appleTranslation: return "Apple Translation (Fast Offline)"
        }
    }

    public var shortName: String {
        switch self {
        case .auto: return "Auto Offline AI"
        case .appleIntelligence: return "Apple Intelligence"
        case .appleTranslation: return "Apple Translation"
        }
    }

    public var descriptionText: String {
        switch self {
        case .auto:
            return "Uses Apple Intelligence on-device LLM for natural Reader translations with automatic fallback, and fast Apple Translation batches for Feed cards."
        case .appleIntelligence:
            return "Uses macOS FoundationModels on-device LLM for context-aware technical AI translation."
        case .appleTranslation:
            return "Uses Apple's dedicated on-device Neural Machine Translation engine for high-speed offline translation."
        }
    }
}

public enum LanguagePackStatus: String, Sendable, Equatable {
    case installed
    case downloadRequired
    case unsupported

    public var displayName: String {
        switch self {
        case .installed: return "Installed Offline"
        case .downloadRequired: return "Download Required"
        case .unsupported: return "Unsupported"
        }
    }
}

public struct OfflineEngineStatus: Sendable, Equatable {
    public let appleIntelligenceAvailable: Bool
    public let appleIntelligenceDetail: String
    public let appleTranslationStatus: LanguagePackStatus

    public init(
        appleIntelligenceAvailable: Bool,
        appleIntelligenceDetail: String,
        appleTranslationStatus: LanguagePackStatus
    ) {
        self.appleIntelligenceAvailable = appleIntelligenceAvailable
        self.appleIntelligenceDetail = appleIntelligenceDetail
        self.appleTranslationStatus = appleTranslationStatus
    }
}

public struct ArticleCardTranslation: Codable, Hashable, Sendable {
    public let articleID: String
    public let languageCode: String
    public let translatedTitle: String
    public let translatedSummary: String
    public let engineUsed: String

    public init(
        articleID: String,
        languageCode: String,
        translatedTitle: String,
        translatedSummary: String,
        engineUsed: String
    ) {
        self.articleID = articleID
        self.languageCode = languageCode
        self.translatedTitle = translatedTitle
        self.translatedSummary = translatedSummary
        self.engineUsed = engineUsed
    }
}

public struct ReaderTranslation: Codable, Hashable, Sendable {
    public let articleID: String
    public let languageCode: String
    public var translatedTitle: String
    public var translatedBlocks: [String: ReaderBlock]
    public var engineUsed: String
    public var isComplete: Bool

    public init(
        articleID: String,
        languageCode: String,
        translatedTitle: String,
        translatedBlocks: [String: ReaderBlock] = [:],
        engineUsed: String,
        isComplete: Bool = false
    ) {
        self.articleID = articleID
        self.languageCode = languageCode
        self.translatedTitle = translatedTitle
        self.translatedBlocks = translatedBlocks
        self.engineUsed = engineUsed
        self.isComplete = isComplete
    }

    public func resolvedBlocks(from original: [ReaderBlock]) -> [ReaderBlock] {
        original.map { block in
            if case .code = block {
                return block
            }
            return translatedBlocks[block.id] ?? block
        }
    }
}

public enum ReaderTranslationEvent: Sendable {
    case started(totalSteps: Int, engineName: String)
    case titleTranslated(String, engineName: String)
    case blockTranslated(blockID: String, block: ReaderBlock, completedSteps: Int, totalSteps: Int, engineName: String)
    case completed(engineName: String, failedBlockCount: Int)
    case needsLanguageDownload(targetCode: String)
    case failed(message: String)
}

public enum CardTranslationEvent: Sendable {
    case started(totalCount: Int)
    case cardTranslated(ArticleCardTranslation, completedCount: Int, totalCount: Int)
    case needsLanguageDownload(targetCode: String)
    case completed
    case failed(message: String)
}
