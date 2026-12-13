import Foundation
import OSLog
#if canImport(FoundationModels)
import FoundationModels
#endif
#if canImport(Translation)
import Translation
#endif

public actor OfflineTranslationService {
    private static let logger = Logger(subsystem: "com.aibrief.core", category: "OfflineTranslationService")
    private static let maxLLMChunkChars = 2_400

    public init() {}

    public func checkAvailability(for target: TranslationTargetLanguage) async -> OfflineEngineStatus {
        let (fmAvailable, fmDetail) = Self.checkFoundationModelsAvailability()
        let trStatus = await Self.checkAppleTranslationStatus(for: target)
        return OfflineEngineStatus(
            appleIntelligenceAvailable: fmAvailable,
            appleIntelligenceDetail: fmDetail,
            appleTranslationStatus: trStatus
        )
    }

    // MARK: - Reader Article Streaming Translation

    public func translateReaderStream(
        article: NewsArticle,
        document: ReaderDocument,
        target: TranslationTargetLanguage,
        engine: OfflineTranslationEngine
    ) -> AsyncStream<ReaderTranslationEvent> {
        AsyncStream { continuation in
            let task = Task {
                await self.runReaderTranslation(
                    article: article,
                    document: document,
                    target: target,
                    engine: engine,
                    continuation: continuation
                )
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func runReaderTranslation(
        article: NewsArticle,
        document: ReaderDocument,
        target: TranslationTargetLanguage,
        engine: OfflineTranslationEngine,
        continuation: AsyncStream<ReaderTranslationEvent>.Continuation
    ) async {
        let translatableBlocks = document.blocks.filter(\.isTranslatable)
        let totalSteps = 1 + translatableBlocks.count

        let (fmAvailable, fmDetail) = Self.checkFoundationModelsAvailability()
        let trStatus = await Self.checkAppleTranslationStatus(for: target)

        let shouldTryLLM: Bool
        switch engine {
        case .auto, .appleIntelligence:
            shouldTryLLM = fmAvailable
        case .appleTranslation:
            shouldTryLLM = false
        }

        if engine == .appleIntelligence && !fmAvailable {
            continuation.yield(.failed(message: "Apple Intelligence is unavailable on this Mac (\(fmDetail))."))
            continuation.finish()
            return
        }

        if !shouldTryLLM {
            if trStatus == .downloadRequired {
                continuation.yield(.needsLanguageDownload(targetCode: target.rawValue))
                continuation.finish()
                return
            }
            if trStatus == .unsupported {
                continuation.yield(.failed(message: "Offline translation to \(target.englishName) is not supported on this macOS version."))
                continuation.finish()
                return
            }
        }

        let initialEngineLabel = shouldTryLLM ? "Apple Intelligence (On-Device)" : "Apple Translation (Offline)"
        continuation.yield(.started(totalSteps: totalSteps, engineName: initialEngineLabel))

        let allowNMT = (engine == .appleTranslation || engine == .auto) && trStatus == .installed
        let nmtHelper = allowNMT ? NMTTranslator(target: target) : nil

        var completedSteps = 0
        var failedBlockCount = 0
        var usedLLMCount = 0
        var usedNMTCount = 0

        let instructions = """
        You are an expert bilingual technology and AI editor. You MUST respond in natural, fluent, accurate \(target.englishName). \
        Keep established AI technical terms, model names, and company names clear and accurate (for example: AI, LLM, Agent, Transformer, OpenAI, Google DeepMind, NVIDIA). \
        Output ONLY the translated text with no commentary, markdown fences, or quotation marks.
        """

        // 1. Translate Title
        let translatedTitle = await translateTextWithFallback(
            article.title,
            preferLLM: shouldTryLLM,
            nmtHelper: nmtHelper,
            instructions: instructions,
            usedLLMCount: &usedLLMCount,
            usedNMTCount: &usedNMTCount
        )

        if Task.isCancelled {
            continuation.finish()
            return
        }

        if let titleResult = translatedTitle {
            completedSteps += 1
            let activeName = currentEngineLabel(llmCount: usedLLMCount, nmtCount: usedNMTCount)
            continuation.yield(.titleTranslated(titleResult, engineName: activeName))
        } else if engine != .appleIntelligence && trStatus == .downloadRequired {
            continuation.yield(.needsLanguageDownload(targetCode: target.rawValue))
            continuation.finish()
            return
        } else {
            continuation.yield(.failed(message: "Unable to translate article offline. Ensure Apple Intelligence or \(target.englishName) language pack is installed."))
            continuation.finish()
            return
        }

        // 2. Translate Blocks Progressively
        for block in translatableBlocks {
            if Task.isCancelled { break }

            if let translatedBlock = await translateBlock(
                block,
                preferLLM: shouldTryLLM,
                nmtHelper: nmtHelper,
                instructions: instructions,
                usedLLMCount: &usedLLMCount,
                usedNMTCount: &usedNMTCount
            ) {
                completedSteps += 1
                let activeName = currentEngineLabel(llmCount: usedLLMCount, nmtCount: usedNMTCount)
                continuation.yield(.blockTranslated(
                    blockID: block.id,
                    block: translatedBlock,
                    completedSteps: completedSteps,
                    totalSteps: totalSteps,
                    engineName: activeName
                ))
            } else {
                completedSteps += 1
                failedBlockCount += 1
            }
        }

        if !Task.isCancelled {
            if !translatableBlocks.isEmpty && failedBlockCount == translatableBlocks.count {
                continuation.yield(.failed(message: "Offline translation could not translate the article body. Please retry or switch engines in Settings."))
            } else {
                let finalEngine = currentEngineLabel(llmCount: usedLLMCount, nmtCount: usedNMTCount)
                continuation.yield(.completed(engineName: finalEngine, failedBlockCount: failedBlockCount))
            }
        }
        continuation.finish()
    }

    // MARK: - Feed Cards Batch Translation

    public func translateCardsStream(
        articles: [NewsArticle],
        target: TranslationTargetLanguage,
        engine: OfflineTranslationEngine
    ) -> AsyncStream<CardTranslationEvent> {
        AsyncStream { continuation in
            let task = Task {
                await self.runCardsTranslation(
                    articles: articles,
                    target: target,
                    engine: engine,
                    continuation: continuation
                )
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func runCardsTranslation(
        articles: [NewsArticle],
        target: TranslationTargetLanguage,
        engine: OfflineTranslationEngine,
        continuation: AsyncStream<CardTranslationEvent>.Continuation
    ) async {
        // Deduplicate by article ID to prevent duplicate keys or redundant batch requests.
        var seenIDs: Set<String> = []
        let uniqueArticles = articles.filter { seenIDs.insert($0.id).inserted }

        guard !uniqueArticles.isEmpty else {
            continuation.yield(.completed)
            continuation.finish()
            return
        }

        let (fmAvailable, fmDetail) = Self.checkFoundationModelsAvailability()
        let trStatus = await Self.checkAppleTranslationStatus(for: target)

        let useBatchNMT: Bool
        switch engine {
        case .auto, .appleTranslation:
            useBatchNMT = trStatus == .installed
        case .appleIntelligence:
            useBatchNMT = false
        }

        if useBatchNMT {
            await runBatchNMTCards(articles: uniqueArticles, target: target, continuation: continuation)
            return
        }

        if engine == .appleTranslation {
            if trStatus == .downloadRequired {
                continuation.yield(.needsLanguageDownload(targetCode: target.rawValue))
            } else {
                continuation.yield(.failed(message: "Offline translation to \(target.englishName) is unavailable."))
            }
            continuation.finish()
            return
        }

        guard fmAvailable else {
            if trStatus == .downloadRequired {
                continuation.yield(.needsLanguageDownload(targetCode: target.rawValue))
            } else {
                continuation.yield(.failed(message: "Apple Intelligence is unavailable (\(fmDetail))."))
            }
            continuation.finish()
            return
        }

        continuation.yield(.started(totalCount: uniqueArticles.count))
        let instructions = """
        You MUST respond in natural, concise \(target.englishName). \
        Translate the English AI news headline or summary. Keep model names and technical acronyms clear. Output ONLY the translation.
        """

        var completed = 0
        var translatedAny = false
        for article in uniqueArticles {
            if Task.isCancelled { break }
            let translatedTitle = await translateWithFoundationModels(article.title, instructions: instructions)
            let translatedSummary: String?
            if article.summary.isEmpty {
                translatedSummary = ""
            } else {
                translatedSummary = await translateWithFoundationModels(article.summary, instructions: instructions)
            }

            completed += 1
            guard let tTitle = translatedTitle else { continue }
            translatedAny = true
            let card = ArticleCardTranslation(
                articleID: article.id,
                languageCode: target.rawValue,
                translatedTitle: tTitle,
                translatedSummary: translatedSummary ?? article.summary,
                engineUsed: "Apple Intelligence"
            )
            continuation.yield(.cardTranslated(card, completedCount: completed, totalCount: uniqueArticles.count))
        }

        if !Task.isCancelled {
            if translatedAny {
                continuation.yield(.completed)
            } else {
                continuation.yield(.failed(message: "Apple Intelligence could not translate the feed cards. Try Apple Translation in Settings."))
            }
        }
        continuation.finish()
    }

    private func runBatchNMTCards(
        articles: [NewsArticle],
        target: TranslationTargetLanguage,
        continuation: AsyncStream<CardTranslationEvent>.Continuation
    ) async {
        #if canImport(Translation)
        if #available(macOS 26.0, *) {
            continuation.yield(.started(totalCount: articles.count))
            let session = TranslationSession(
                installedSource: Locale.Language(identifier: "en"),
                target: target.localeLanguage
            )

            var requests: [TranslationSession.Request] = []
            var originalByID = Dictionary(articles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            var pendingTitles: [String: String] = [:]
            var pendingSummaries: [String: String] = [:]

            for article in articles {
                requests.append(TranslationSession.Request(sourceText: article.title, clientIdentifier: "t|\(article.id)"))
                if !article.summary.isEmpty {
                    requests.append(TranslationSession.Request(sourceText: article.summary, clientIdentifier: "s|\(article.id)"))
                } else {
                    pendingSummaries[article.id] = ""
                }
            }

            var completed = 0
            do {
                for try await response in session.translate(batch: requests) {
                    if Task.isCancelled { break }
                    guard let cid = response.clientIdentifier else { continue }
                    let parts = cid.split(separator: "|", maxSplits: 1)
                    guard parts.count == 2 else { continue }
                    let kind = String(parts[0])
                    let articleID = String(parts[1])

                    if kind == "t" {
                        pendingTitles[articleID] = response.targetText
                    } else if kind == "s" {
                        pendingSummaries[articleID] = response.targetText
                    }

                    if let tTitle = pendingTitles[articleID],
                       let tSummary = pendingSummaries[articleID],
                       originalByID.removeValue(forKey: articleID) != nil {
                        pendingTitles.removeValue(forKey: articleID)
                        pendingSummaries.removeValue(forKey: articleID)
                        completed += 1
                        let card = ArticleCardTranslation(
                            articleID: articleID,
                            languageCode: target.rawValue,
                            translatedTitle: tTitle,
                            translatedSummary: tSummary,
                            engineUsed: "Apple Translation"
                        )
                        continuation.yield(.cardTranslated(card, completedCount: completed, totalCount: articles.count))
                    }
                }
                if !Task.isCancelled {
                    continuation.yield(.completed)
                }
            } catch {
                if !(error is CancellationError) {
                    Self.logger.error("Batch NMT translation failed: \(error.localizedDescription, privacy: .public)")
                    continuation.yield(.failed(message: error.localizedDescription))
                }
            }
            continuation.finish()
            return
        }
        #endif
        continuation.yield(.failed(message: "Apple Translation offline session requires macOS 26 or newer."))
        continuation.finish()
    }

    // MARK: - Block & Text Translation Helpers

    private func translateBlock(
        _ block: ReaderBlock,
        preferLLM: Bool,
        nmtHelper: NMTTranslator?,
        instructions: String,
        usedLLMCount: inout Int,
        usedNMTCount: inout Int
    ) async -> ReaderBlock? {
        let text: String
        switch block {
        case .heading(_, _, let t), .paragraph(_, let t), .quote(_, let t):
            text = t
        case .image(_, _, let caption?) where !caption.isEmpty:
            text = caption
        case .bulletList(let id, let items):
            var translatedItems: [String] = []
            var anyTranslated = false
            for item in items {
                if Task.isCancelled { return nil }
                if let translated = await translateTextWithFallback(
                    item,
                    preferLLM: preferLLM,
                    nmtHelper: nmtHelper,
                    instructions: instructions,
                    usedLLMCount: &usedLLMCount,
                    usedNMTCount: &usedNMTCount
                ) {
                    translatedItems.append(translated)
                    anyTranslated = true
                } else {
                    translatedItems.append(item)
                }
            }
            return anyTranslated ? .bulletList(id: id, items: translatedItems) : nil
        default:
            return nil // code blocks and images without captions stay as they are
        }

        guard let translated = await translateTextWithFallback(
            text,
            preferLLM: preferLLM,
            nmtHelper: nmtHelper,
            instructions: instructions,
            usedLLMCount: &usedLLMCount,
            usedNMTCount: &usedNMTCount
        ) else { return nil }

        switch block {
        case .heading(let id, let level, _): return .heading(id: id, level: level, text: translated)
        case .paragraph(let id, _): return .paragraph(id: id, text: translated)
        case .quote(let id, _): return .quote(id: id, text: translated)
        case .image(let id, let url, _): return .image(id: id, url: url, caption: translated)
        default: return nil
        }
    }

    private func translateTextWithFallback(
        _ text: String,
        preferLLM: Bool,
        nmtHelper: NMTTranslator?,
        instructions: String,
        usedLLMCount: inout Int,
        usedNMTCount: inout Int
    ) async -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return text }

        if preferLLM {
            if let llmText = await translateWithFoundationModelsChunked(trimmed, instructions: instructions) {
                usedLLMCount += 1
                return llmText
            }
            if let nmtHelper, let nmtText = await nmtHelper.translate(trimmed) {
                usedNMTCount += 1
                return nmtText
            }
            return nil
        } else {
            if let nmtHelper, let nmtText = await nmtHelper.translate(trimmed) {
                usedNMTCount += 1
                return nmtText
            }
            return nil
        }
    }

    private func translateWithFoundationModelsChunked(_ text: String, instructions: String) async -> String? {
        guard text.count > Self.maxLLMChunkChars else {
            return await translateWithFoundationModels(text, instructions: instructions)
        }
        let chunks = Self.splitIntoChunks(text, maxLength: Self.maxLLMChunkChars)
        var translatedChunks: [String] = []
        translatedChunks.reserveCapacity(chunks.count)
        for chunk in chunks {
            if Task.isCancelled { return nil }
            guard let translated = await translateWithFoundationModels(chunk, instructions: instructions) else {
                return nil
            }
            translatedChunks.append(translated)
        }
        return translatedChunks.joined(separator: " ")
    }

    static func splitIntoChunks(_ text: String, maxLength: Int) -> [String] {
        guard maxLength > 0, text.count > maxLength else {
            return [text]
        }

        var chunks: [String] = []
        var current = ""

        func flushCurrent() {
            let remainder = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !remainder.isEmpty {
                chunks.append(remainder)
            }
            current = ""
        }

        func appendOversizedText(_ oversized: String) {
            for token in oversized.split(whereSeparator: \.isWhitespace).map(String.init) {
                if token.count > maxLength {
                    flushCurrent()
                    var start = token.startIndex
                    while start < token.endIndex {
                        let end = token.index(start, offsetBy: maxLength, limitedBy: token.endIndex) ?? token.endIndex
                        chunks.append(String(token[start..<end]))
                        start = end
                    }
                } else if current.isEmpty {
                    current = token
                } else if current.count + 1 + token.count <= maxLength {
                    current += " " + token
                } else {
                    flushCurrent()
                    current = token
                }
            }
        }

        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .bySentences) { sentence, _, _, _ in
            guard let sentence else { return }
            let trimmedSentence = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedSentence.isEmpty else { return }

            if trimmedSentence.count > maxLength {
                flushCurrent()
                appendOversizedText(trimmedSentence)
            } else if current.isEmpty {
                current = sentence.count > maxLength ? trimmedSentence : sentence
            } else if current.count + sentence.count <= maxLength {
                current += sentence
            } else {
                flushCurrent()
                current = sentence.count > maxLength ? trimmedSentence : sentence
            }
        }

        flushCurrent()
        return chunks.isEmpty ? [text] : chunks
    }

    private func translateWithFoundationModels(_ text: String, instructions: String) async -> String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
            guard model.isAvailable else { return nil }
            let session = LanguageModelSession(model: model, instructions: instructions)
            do {
                let response = try await session.respond(to: text)
                let cleaned = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                return cleaned.isEmpty ? nil : cleaned
            } catch {
                if !(error is CancellationError) {
                    Self.logger.debug("FoundationModels translation error: \(error.localizedDescription, privacy: .public)")
                }
                return nil
            }
        }
        #endif
        return nil
    }

    private func currentEngineLabel(llmCount: Int, nmtCount: Int) -> String {
        switch (llmCount > 0, nmtCount > 0) {
        case (true, false): return "Apple Intelligence (On-Device)"
        case (false, true): return "Apple Translation (Offline)"
        case (true, true): return "Apple Intelligence + Translation"
        case (false, false): return "Offline Mac AI"
        }
    }

    // MARK: - Reusable NMT Session Helper

    private final class NMTTranslator: @unchecked Sendable {
        #if canImport(Translation)
        private let sessionStorage: AnyObject?
        #endif

        init(target: TranslationTargetLanguage) {
            #if canImport(Translation)
            if #available(macOS 26.0, *) {
                self.sessionStorage = TranslationSession(
                    installedSource: Locale.Language(identifier: "en"),
                    target: target.localeLanguage
                )
            } else {
                self.sessionStorage = nil
            }
            #endif
        }

        func translate(_ text: String) async -> String? {
            #if canImport(Translation)
            if #available(macOS 26.0, *), let session = sessionStorage as? TranslationSession {
                do {
                    let response = try await session.translate(text)
                    let cleaned = response.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
                    return cleaned.isEmpty ? nil : cleaned
                } catch {
                    if !(error is CancellationError) {
                        OfflineTranslationService.logger.debug("Apple Translation error: \(error.localizedDescription, privacy: .public)")
                    }
                    return nil
                }
            }
            #endif
            return nil
        }
    }

    // MARK: - Availability Probes

    private static func checkFoundationModelsAvailability() -> (Bool, String) {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
            switch model.availability {
            case .available:
                return (true, "Ready on Apple Silicon")
            case .unavailable(let reason):
                return (false, String(describing: reason))
            @unknown default:
                return (false, "Unavailable")
            }
        }
        return (false, "Requires macOS 26+")
        #else
        return (false, "Framework unavailable")
        #endif
    }

    private static func checkAppleTranslationStatus(for target: TranslationTargetLanguage) async -> LanguagePackStatus {
        #if canImport(Translation)
        let availability = LanguageAvailability()
        let status = await availability.status(
            from: Locale.Language(identifier: "en"),
            to: target.localeLanguage
        )
        switch status {
        case .installed:
            return .installed
        case .supported:
            return .downloadRequired
        case .unsupported:
            return .unsupported
        @unknown default:
            return .unsupported
        }
        #else
        return .unsupported
        #endif
    }
}
