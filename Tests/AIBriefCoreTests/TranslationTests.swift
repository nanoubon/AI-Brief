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
}
