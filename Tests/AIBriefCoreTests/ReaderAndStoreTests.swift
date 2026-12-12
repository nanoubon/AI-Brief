import Foundation
import Testing
@testable import AIBriefCore

@Suite("Reader, Metadata & Persistence Tests")
struct ReaderAndStoreTests {
    @Test("ReaderContentExtractor parses semantic blocks and strips noise")
    func extractsArticleBlocks() throws {
        let html = """
        <!doctype html>
        <html>
          <head>
            <title>Deep Dive Into Reasoning Models</title>
            <meta property="og:image" content="/images/hero.png" />
            <script>console.log("ignore me");</script>
          </head>
          <body>
            <nav><a href="/">Home</a><a href="/about">About</a></nav>
            <article>
              <h1>Deep Dive Into Reasoning Models</h1>
              <p>Modern reasoning architectures allocate adaptive test-time compute to verify intermediate steps before emitting a final response.</p>
              <h2>Key Architectural Gains</h2>
              <p>Across mathematics, formal verification, and multi-file software engineering benchmarks, structured search improves accuracy significantly.</p>
              <blockquote>Verification turns raw generation into dependable engineering.</blockquote>
              <pre><code>let steps = plan(query: prompt)</code></pre>
              <ul>
                <li>Lower hallucination rate on multi-hop tasks</li>
                <li>Predictable latency budgets for interactive tools</li>
              </ul>
              <figure>
                <img src="/images/chart.png" />
                <figcaption>Benchmark latency scaling</figcaption>
              </figure>
            </article>
            <footer><p>Accept cookies to continue reading.</p></footer>
          </body>
        </html>
        """

        let url = try #require(URL(string: "https://example.org/blog/reasoning"))
        let doc = ReaderContentExtractor.extract(html: html, url: url)

        #expect(doc.extractionSucceeded == true)
        #expect(doc.title == "Deep Dive Into Reasoning Models")
        #expect(doc.heroImageURL?.absoluteString == "https://example.org/images/hero.png")
        #expect(doc.blocks.count >= 6)
        #expect(doc.wordCount > 35)
    }

    @Test("ReaderContentExtractor handles nested <article> tags, <h4> headings, and short paragraphs")
    func extractsNestedArticleWithoutTruncation() throws {
        let html = """
        <html>
          <head><title>Nested Article Test</title></head>
          <body>
            <article>
              <p>Opening paragraph explaining the full experimental setup and why test-time compute matters.</p>
              <article class="related-card">
                <p>Related card snippet inside the main article body.</p>
              </article>
              <h4>Detailed Findings</h4>
              <p>It works well.</p>
              <p>Final conclusion paragraph that must remain intact even after a nested article card closes earlier in the markup.</p>
            </article>
          </body>
        </html>
        """

        let url = try #require(URL(string: "https://example.org/blog/nested"))
        let doc = ReaderContentExtractor.extract(html: html, url: url)

        #expect(doc.extractionSucceeded == true)
        let texts: [String] = doc.blocks.compactMap { block in
            switch block {
            case .heading(_, _, let t), .paragraph(_, let t): return t
            default: return nil
            }
        }
        #expect(texts.contains("Detailed Findings"))
        #expect(texts.contains("It works well."))
        #expect(texts.contains(where: { $0.contains("Final conclusion paragraph") }))
    }

    @Test("ReaderContentExtractor flags short JS-shell pages for Full Web fallback")
    func flagsShortContent() throws {
        let html = """
        <html><head><title>Loading...</title></head><body><div id="root">Please enable JavaScript.</div></body></html>
        """
        let url = try #require(URL(string: "https://example.org/spa"))
        let doc = ReaderContentExtractor.extract(html: html, url: url)

        #expect(doc.extractionSucceeded == false)
    }

    @Test("MetadataEnricher handles reversed meta attribute order, relative URLs, and rejects non-web image schemes")
    func extractsOpenGraphRegardlessOfAttributeOrder() throws {
        let html = """
        <html>
          <head>
            <meta content="/assets/cover-og.webp" property="og:image" />
            <meta content="An inside look at next-generation open weight models and inference." name="description" />
          </head>
          <body></body>
        </html>
        """
        let base = try #require(URL(string: "https://labs.example.ai/posts/v2"))
        let meta = MetadataEnricher.extractMetadata(fromHTML: html, baseURL: base)

        #expect(meta.imageURL?.absoluteString == "https://labs.example.ai/assets/cover-og.webp")
        #expect(meta.description == "An inside look at next-generation open weight models and inference.")

        let badSchemeHTML = """
        <html><head><meta property="og:image" content="file:///etc/hosts" /></head></html>
        """
        let badMeta = MetadataEnricher.extractMetadata(fromHTML: badSchemeHTML, baseURL: base)
        #expect(badMeta.imageURL == nil)
    }

    @Test("LocalStore persists articles, bookmarks, read IDs, and custom RSS sources")
    func localStoreRoundTrip() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AIBriefTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LocalStore(baseDirectory: tempDir)
        let article = NewsArticle(
            title: "Test Story",
            summary: "Summary text",
            link: try #require(URL(string: "https://example.com/story-1")),
            publishedAt: Date(timeIntervalSince1970: 1_796_800_000),
            sourceID: "openai-news",
            sourceName: "OpenAI News",
            category: .modelsAndLabs
        )

        await store.saveCachedArticles([article])
        let loadedArticles = await store.loadCachedArticles()
        #expect(loadedArticles.count == 1)
        #expect(loadedArticles[0].id == article.id)

        let snap = BookmarkSnapshot(bookmarkedIDs: [article.id], savedArticles: [article.id: article])
        await store.saveBookmarks(snap)
        let loadedBookmarks = await store.loadBookmarks()
        #expect(loadedBookmarks.bookmarkedIDs.contains(article.id))
        #expect(loadedBookmarks.savedArticles[article.id]?.title == "Test Story")

        await store.saveReadIDs([article.id])
        let loadedReads = await store.loadReadIDs()
        #expect(loadedReads == [article.id])

        let custom = NewsSource(
            id: "custom-1",
            name: "Custom AI",
            feedURL: try #require(URL(string: "https://custom.ai/rss.xml")),
            homepageURL: try #require(URL(string: "https://custom.ai")),
            format: .rss,
            category: .research,
            isCustom: true
        )
        await store.saveSources(DefaultSources.all + [custom])
        let loadedSources = await store.loadSources()
        #expect(loadedSources.contains(where: { $0.id == "custom-1" && $0.isCustom }))
        #expect(loadedSources.count == DefaultSources.all.count + 1)
    }

    @Test("LocalStore safely loads sources file containing duplicate IDs")
    func localStoreHandlesDuplicateSourceIDs() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AIBriefTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LocalStore(baseDirectory: tempDir)
        let custom1 = NewsSource(
            id: "custom-dup",
            name: "Custom First",
            feedURL: try #require(URL(string: "https://first.example.ai/rss.xml")),
            homepageURL: try #require(URL(string: "https://first.example.ai")),
            format: .rss,
            category: .research,
            isCustom: true
        )
        let custom2 = NewsSource(
            id: "custom-dup",
            name: "Custom Duplicate",
            feedURL: try #require(URL(string: "https://second.example.ai/rss.xml")),
            homepageURL: try #require(URL(string: "https://second.example.ai")),
            format: .rss,
            category: .research,
            isCustom: true
        )

        // Save duplicate built-in and duplicate custom entries
        await store.saveSources(DefaultSources.all + [DefaultSources.all[0], custom1, custom2])
        let loaded = await store.loadSources()
        let ids = loaded.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(loaded.filter { $0.id == "custom-dup" }.count == 1)
    }

    @Test("LocalStore moves an unreadable bookmarks file aside instead of letting a save overwrite it")
    func localStoreKeepsUnreadableFile() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AIBriefTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let file = tempDir.appendingPathComponent("bookmarks.json")
        try Data("{\"old\": \"format\"}".utf8).write(to: file)

        let store = LocalStore(baseDirectory: tempDir)
        #expect(await store.loadBookmarks().bookmarkedIDs.isEmpty)
        await store.saveBookmarks(BookmarkSnapshot())

        let backup = try Data(contentsOf: file.appendingPathExtension("corrupt"))
        #expect(String(decoding: backup, as: UTF8.self).contains("old"))
    }
}
