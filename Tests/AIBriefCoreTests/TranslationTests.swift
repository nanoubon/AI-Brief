import Foundation
import Testing
@testable import AIBriefCore

@Suite("Offline Translation Tests")
struct TranslationTests {
    @Test("Target languages provide valid Locale.Language and short badges")
    func targetLanguageMetadata() {
        #expect(TranslationTargetLanguage.thai.rawValue == "th")
        #expect(TranslationTargetLanguage.thai.shortBadge == "TH")
        #expect(TranslationTargetLanguage.thai.nativeName == "ไทย")
        #expect(TranslationTargetLanguage.japanese.localeLanguage.languageCode?.identifier == "ja")
        #expect(TranslationTargetLanguage.allCases.count == 7)
    }

    @Test("ReaderTranslation preserves code blocks verbatim while replacing translated prose")
    func preservesCodeBlocksInResolvedBlocks() {
        let original: [ReaderBlock] = [
            .heading(id: "b-0", level: 2, text: "Introduction"),
            .paragraph(id: "b-1", text: "AI agents run simulations."),
            .code(id: "b-2", text: "let model = SystemLanguageModel.default"),
            .quote(id: "b-3", text: "Safety first.")
        ]

        let translation = ReaderTranslation(
            articleID: "art-1",
            languageCode: "th",
            translatedTitle: "หัวข้อภาษาไทย",
            translatedBlocks: [
                "b-0": .heading(id: "b-0", level: 2, text: "บทนำ"),
                "b-1": .paragraph(id: "b-1", text: "เอเจนต์ AI รันการจำลอง"),
                "b-2": .paragraph(id: "b-2", text: "SHOULD NEVER REPLACE CODE"),
                "b-3": .quote(id: "b-3", text: "ความปลอดภัยมาก่อน")
            ],
            engineUsed: "Apple Intelligence (On-Device)",
            isComplete: true
        )

        let resolved = translation.resolvedBlocks(from: original)
        #expect(resolved.count == 4)
        if case .heading(_, _, let text) = resolved[0] {
            #expect(text == "บทนำ")
        } else {
            Issue.record("Expected translated heading")
        }
        if case .code(_, let codeText) = resolved[2] {
            #expect(codeText == "let model = SystemLanguageModel.default")
        } else {
            Issue.record("Expected original code block preserved")
        }
        if case .quote(_, let quoteText) = resolved[3] {
            #expect(quoteText == "ความปลอดภัยมาก่อน")
        } else {
            Issue.record("Expected translated quote")
        }
    }

    @Test("ReaderTranslationEvent.completed reports partial failure counts")
    func readerTranslationCompletedCarriesFailureCount() {
        let clean = ReaderTranslationEvent.completed(engineName: "Apple Translation", failedBlockCount: 0)
        let partial = ReaderTranslationEvent.completed(engineName: "Apple Intelligence", failedBlockCount: 2)

        if case .completed(let engine, let failed) = clean {
            #expect(engine == "Apple Translation")
            #expect(failed == 0)
        } else {
            Issue.record("Expected .completed event")
        }

        if case .completed(let engine, let failed) = partial {
            #expect(engine == "Apple Intelligence")
            #expect(failed == 2)
        } else {
            Issue.record("Expected .completed event")
        }
    }

    @Test("OfflineTranslationService probes Mac on-device availability cleanly")
    func probesAvailability() async {
        let service = OfflineTranslationService()
        let status = await service.checkAvailability(for: .thai)
        #expect(!status.appleIntelligenceDetail.isEmpty)
        #expect(status.appleTranslationStatus == .installed || status.appleTranslationStatus == .downloadRequired || status.appleTranslationStatus == .unsupported)
    }

    @Test("ReaderBlock.isTranslatable skips code and uncaptioned images")
    func readerBlockIsTranslatable() throws {
        let imgURL = try #require(URL(string: "https://example.com/fig.png"))
        #expect(ReaderBlock.heading(id: "h", level: 2, text: "Title").isTranslatable)
        #expect(ReaderBlock.paragraph(id: "p", text: "Body").isTranslatable)
        #expect(ReaderBlock.quote(id: "q", text: "Quote").isTranslatable)
        #expect(ReaderBlock.bulletList(id: "l", items: ["One"]).isTranslatable)
        #expect(!ReaderBlock.code(id: "c", text: "let x = 1").isTranslatable)
        #expect(!ReaderBlock.image(id: "i1", url: imgURL, caption: nil).isTranslatable)
        #expect(!ReaderBlock.image(id: "i2", url: imgURL, caption: "").isTranslatable)
        #expect(ReaderBlock.image(id: "i3", url: imgURL, caption: "Figure 1").isTranslatable)
    }

    @Test("splitIntoChunks bounds multi-sentence, single long sentence, and unspaced tokens")
    func splitIntoChunksBoundsAllCases() {
        let multi = "First sentence. Second sentence. Third sentence."
        let multiChunks = OfflineTranslationService.splitIntoChunks(multi, maxLength: 32)
        #expect(multiChunks.allSatisfy { $0.count <= 32 })
        #expect(multiChunks.joined(separator: " ").contains("Third sentence."))

        let longSentence = "One long single sentence with many separate words that exceeds the limit easily."
        let wordChunks = OfflineTranslationService.splitIntoChunks(longSentence, maxLength: 20)
        #expect(wordChunks.count >= 4)
        #expect(wordChunks.allSatisfy { $0.count <= 20 })
        #expect(wordChunks.joined(separator: " ") == longSentence)

        let unspaced = String(repeating: "a", count: 45)
        let charChunks = OfflineTranslationService.splitIntoChunks(unspaced, maxLength: 20)
        #expect(charChunks.map(\.count) == [20, 20, 5])
        #expect(charChunks.joined() == unspaced)
    }
}
