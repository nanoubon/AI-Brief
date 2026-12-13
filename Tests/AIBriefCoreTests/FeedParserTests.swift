import Foundation
import Testing
@testable import AIBriefCore

@Suite("Feed Parser & Aggregator Tests")
struct FeedParserTests {
    @Test("Parses RSS 2.0 feed with CDATA, media:content, dc:creator, and RFC822 date")
    func parsesRSS2Feed() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:media="http://search.yahoo.com/mrss/" version="2.0">
          <channel>
            <title>OpenAI News</title>
            <link>https://openai.com/news</link>
            <item>
              <title><![CDATA[How Mazda and OpenAI &amp; Co are building agents]]></title>
              <description><![CDATA[Mazda &amp; OpenAI explore AI agents for automotive design.]]></description>
              <link>https://openai.com/index/mazda-openai?utm_source=rss&amp;utm_medium=feed</link>
              <dc:creator><![CDATA[OpenAI Research]]></dc:creator>
              <category><![CDATA[AI Adoption]]></category>
              <media:content url="https://cdn.openai.com/hero.jpg" medium="image" />
              <pubDate>Wed, 09 Dec 2026 16:04:39 GMT</pubDate>
            </item>
          </channel>
        </rss>
        """

        let source = try #require(DefaultSources.all.first { $0.id == "openai-news" })
        let articles = try FeedParser.parse(data: Data(xml.utf8), source: source)

        #expect(articles.count == 1)
        let first = articles[0]
        #expect(first.title == "How Mazda and OpenAI & Co are building agents")
        #expect(first.summary == "Mazda & OpenAI explore AI agents for automotive design.")
        #expect(first.author == "OpenAI Research")
        #expect(first.imageURL?.absoluteString == "https://cdn.openai.com/hero.jpg")
        #expect(first.tags == ["AI Adoption"])
        #expect(first.sourceID == "openai-news")
        #expect(first.category == .modelsAndLabs)

        // Canonical ID strips utm_ params
        let cleanURL = try #require(URL(string: "https://openai.com/index/mazda-openai"))
        #expect(first.id == HTMLUtilities.stableArticleID(for: cleanURL))
    }

    @Test("Parses Atom 1.0 feed with HTML entities and embedded image")
    func parsesAtomFeed() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>AI | The Verge</title>
          <entry>
            <author><name>Jay Peters</name></author>
            <title type="html"><![CDATA[Google&#8217;s Gemini Agent Rolls Out]]></title>
            <link rel="alternate" type="text/html" href="https://www.theverge.com/tech/1052532/google-gemini-agent" />
            <published>2026-12-09T09:30:00-05:00</published>
            <summary type="html"><![CDATA[Google is rolling out its Gemini agent [&#8230;]]]></summary>
            <content type="html">
              &lt;img src="https://platform.theverge.com/uploads/gemini.jpg?quality=90&amp;#038;strip=all" /&gt;
              &lt;p&gt;Full story details inside.&lt;/p&gt;
            </content>
            <category term="AI" />
          </entry>
        </feed>
        """

        let source = try #require(DefaultSources.all.first { $0.id == "the-verge-ai" })
        let articles = try FeedParser.parse(data: Data(xml.utf8), source: source)

        #expect(articles.count == 1)
        let item = articles[0]
        #expect(item.title == "Google\u{2019}s Gemini Agent Rolls Out")
        #expect(item.summary == "Google is rolling out its Gemini agent [\u{2026}]")
        #expect(item.author == "Jay Peters")
        #expect(item.imageURL?.absoluteString == "https://platform.theverge.com/uploads/gemini.jpg?quality=90&strip=all")
        #expect(item.tags == ["AI"])
    }

    @Test("Atom parser ignores nested <source> metadata and prioritizes alternate text/html links")
    func atomHandlesNestedSourceAndLinkPriority() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Research Feed</title>
          <entry>
            <title>Actual Entry Title</title>
            <link rel="self" type="application/atom+xml" href="https://example.com/feed/entry-1" />
            <link rel="alternate" type="application/pdf" href="https://example.com/paper.pdf" />
            <link rel="alternate" type="text/html" href="https://example.com/paper.html" />
            <published>2026-12-09T10:00:00Z</published>
            <summary>Entry abstract text.</summary>
            <source>
              <title>Nested Origin Feed Title</title>
              <updated>2020-01-01T00:00:00Z</updated>
              <link rel="alternate" type="text/html" href="https://origin.example.com/" />
            </source>
          </entry>
        </feed>
        """

        let source = try #require(DefaultSources.all.first { $0.id == "the-verge-ai" })
        let articles = try FeedParser.parse(data: Data(xml.utf8), source: source)

        #expect(articles.count == 1)
        #expect(articles[0].title == "Actual Entry Title")
        #expect(articles[0].link.absoluteString == "https://example.com/paper.html")
        #expect(articles[0].publishedAt == FeedParser.parseDate("2026-12-09T10:00:00Z"))
    }

    @Test("RSS enclosure recognizes image extensions with query parameters and rejects non-web URLs")
    func rssEnclosureQueryParamsAndSchemeValidation() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>AI Blog</title>
            <item>
              <title>Query Param Image</title>
              <link>https://example.com/post-1</link>
              <enclosure url="https://cdn.example.com/cover.webp?w=1200&amp;q=85" />
            </item>
            <item>
              <title>Unsafe Enclosure</title>
              <link>https://example.com/post-2</link>
              <enclosure url="file:///etc/passwd.jpg" type="image/jpeg" />
            </item>
          </channel>
        </rss>
        """

        let source = try #require(DefaultSources.all.first { $0.id == "openai-news" })
        let articles = try FeedParser.parse(data: Data(xml.utf8), source: source)

        #expect(articles.count == 2)
        #expect(articles[0].imageURL?.absoluteString == "https://cdn.example.com/cover.webp?w=1200&q=85")
        #expect(articles[1].imageURL == nil)
    }

    @Test("Single-pass HTML entity decoding does not double-decode escaped entities")
    func singlePassUnescapeHTML() {
        #expect(HTMLUtilities.unescapeHTML("&amp;lt;script&amp;gt;") == "&lt;script&gt;")
        #expect(HTMLUtilities.unescapeHTML("&amp;#8230;") == "&#8230;")
        #expect(HTMLUtilities.unescapeHTML("A &amp; B &#x2014; C &#8217;s") == "A & B \u{2014} C \u{2019}s")
    }

    @Test("isWebURL and extractFirstImageURL allow only http/https schemes")
    func webURLValidation() throws {
        #expect(HTMLUtilities.isWebURL(try #require(URL(string: "https://example.com/img.png"))))
        #expect(HTMLUtilities.isWebURL(try #require(URL(string: "http://example.com/img.png"))))
        #expect(!HTMLUtilities.isWebURL(try #require(URL(string: "file:///tmp/a.png"))))
        #expect(!HTMLUtilities.isWebURL(try #require(URL(string: "javascript:alert(1)"))))

        let base = try #require(URL(string: "https://example.com/article"))
        let unsafeHTML = "<img src=\"file:///tmp/secret.png\" /><img src=\"javascript:alert(1)\" />"
        #expect(HTMLUtilities.extractFirstImageURL(fromHTML: unsafeHTML, baseURL: base) == nil)
    }

    @Test("Cleans arXiv announcement prefix from descriptions")
    func cleansArxivPrefix() throws {
        let xml = """
        <?xml version='1.0' encoding='UTF-8'?>
        <rss version="2.0">
          <channel>
            <title>cs.AI updates</title>
            <item>
              <title>Trustworthy LLMs for Healthcare</title>
              <link>https://arxiv.org/abs/2612.11759</link>
              <description>arXiv:2612.11759v1 Announce Type: new
              Abstract: We benchmark clinical safety across frontier models.</description>
              <pubDate>Wed, 09 Dec 2026 05:15:23 +0000</pubDate>
            </item>
          </channel>
        </rss>
        """

        let source = try #require(DefaultSources.all.first { $0.id == "arxiv-cs-ai" })
        let articles = try FeedParser.parse(data: Data(xml.utf8), source: source)

        #expect(articles.count == 1)
        #expect(articles[0].summary == "We benchmark clinical safety across frontier models.")
    }

    @Test("Deduplicates by canonical URL and keeps richer item sorted newest-first")
    func deduplicatesAndSorts() throws {
        let now = Date()
        let older = now.addingTimeInterval(-3600)

        let bare = NewsArticle(
            title: "Frontier Release",
            summary: "Short",
            link: try #require(URL(string: "https://example.com/post/?utm_source=a")),
            imageURL: nil,
            publishedAt: older,
            sourceID: "s1",
            sourceName: "Source 1",
            category: .modelsAndLabs
        )

        let rich = NewsArticle(
            title: "Frontier Release",
            summary: "Much richer summary describing everything about the frontier model release in detail.",
            link: try #require(URL(string: "https://example.com/post")),
            imageURL: try #require(URL(string: "https://example.com/cover.png")),
            publishedAt: older,
            sourceID: "s1",
            sourceName: "Source 1",
            category: .modelsAndLabs
        )

        let newest = NewsArticle(
            title: "Brand New Story",
            summary: "Just published",
            link: try #require(URL(string: "https://example.com/newest")),
            publishedAt: now,
            sourceID: "s2",
            sourceName: "Source 2",
            category: .industry
        )

        let result = FeedAggregator.deduplicateAndSort([bare, rich, newest])
        #expect(result.count == 2)
        #expect(result[0].title == "Brand New Story")
        #expect(result[1].imageURL?.absoluteString == "https://example.com/cover.png")
    }

    @Test("Title-merge never leaves two articles with the same ID")
    func dedupeKeepsIDsUnique() throws {
        func make(_ title: String, _ link: String, image: Bool = false) throws -> NewsArticle {
            NewsArticle(
                title: title, summary: "s", link: try #require(URL(string: link)),
                imageURL: image ? URL(string: "https://example.com/i.png") : nil,
                publishedAt: Date(), sourceID: "s1", sourceName: "S1", category: .industry
            )
        }
        // A and B share a title; B is richer. C reuses B's link with an edited title.
        let a = try make("Same Title", "https://example.com/a")
        let b = try make("Same Title", "https://example.com/b", image: true)
        let c = try make("Edited Title", "https://example.com/b")

        let result = FeedAggregator.deduplicateAndSort([a, b, c])
        #expect(Set(result.map(\.id)).count == result.count)
        #expect(result.count == 1)
    }

    @Test("Merge drops articles from sources that are turned off")
    func mergeDropsDisabledSources() throws {
        let on = NewsArticle(title: "On", summary: "", link: try #require(URL(string: "https://example.com/on")),
                             publishedAt: Date(), sourceID: "on", sourceName: "On", category: .industry)
        let off = NewsArticle(title: "Off", summary: "", link: try #require(URL(string: "https://example.com/off")),
                              publishedAt: Date(), sourceID: "off", sourceName: "Off", category: .industry)
        #expect(FeedAggregator.merge([on, off], keepingSourceIDs: ["on"]).map(\.sourceID) == ["on"])
        #expect(FeedAggregator.merge([on, off], keepingSourceIDs: []).isEmpty)
    }

    @Test("Skips items whose link is not http(s) and prefers <published> over <updated>")
    func rejectsNonWebLinksAndUsesPublishedDate() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Test</title>
          <entry>
            <title>Local app link</title>
            <link rel="alternate" href="file:///System/Applications/Calculator.app" />
          </entry>
          <entry>
            <title>Edited post</title>
            <link rel="alternate" href="https://example.com/edited" />
            <updated>2026-12-09T12:00:00Z</updated>
            <published>2026-01-01T00:00:00Z</published>
          </entry>
        </feed>
        """
        let source = try #require(DefaultSources.all.first { $0.id == "the-verge-ai" })
        let articles = try FeedParser.parse(data: Data(xml.utf8), source: source)

        #expect(articles.map(\.title) == ["Edited post"])
        #expect(articles.first?.publishedAt == FeedParser.parseDate("2026-01-01T00:00:00Z"))
    }

    @Test("Filters generic site-logo OG URLs while keeping real thumbnails")
    func filtersGenericLogoURLs() {
        #expect(HTMLUtilities.isGenericLogoOrBadImageURL("https://arxiv.org/static/browse/0.3.4/images/arxiv-logo-fb.png"))
        #expect(HTMLUtilities.isGenericLogoOrBadImageURL("https://example.com/favicon.ico"))
        #expect(HTMLUtilities.isGenericLogoOrBadImageURL("https://example.com/site-logo.png?w=200"))
        #expect(HTMLUtilities.isGenericLogoOrBadImageURL("https://example.com/diagram.svg?v=2"))
        #expect(!HTMLUtilities.isGenericLogoOrBadImageURL("https://images.ctfassets.net/kftzwdyauwt9/hero.png?w=1600"))
        #expect(HTMLUtilities.isGenericLogoOrBadImageURL("https://example.com/diagram.svg#layer1"))
        #expect(HTMLUtilities.isGenericLogoOrBadImageURL("https://example.com/favicon.ico#v2"))
    }

    @Test("canonicalURL preserves percent-encoded slashes and strips multiple trailing slashes")
    func canonicalURLPreservesEncodedSlashesAndStripsTrailingSlashes() throws {
        let encoded = try #require(URL(string: "https://example.com/items/a%2Fb///"))
        let canonical = HTMLUtilities.canonicalURL(encoded)
        #expect(canonical.absoluteString == "https://example.com/items/a%2Fb")

        let root = try #require(URL(string: "https://example.com/"))
        #expect(HTMLUtilities.canonicalURL(root).absoluteString == "https://example.com/")
    }

    @Test("Empty <published/> does not overwrite valid <updated> date in Atom entries")
    func emptyPublishedDoesNotOverwriteUpdatedDate() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Test</title>
          <entry>
            <title>Updated Only Entry</title>
            <link rel="alternate" href="https://example.com/updated-only" />
            <updated>2026-12-09T12:00:00Z</updated>
            <published></published>
          </entry>
        </feed>
        """
        let source = try #require(DefaultSources.all.first { $0.id == "the-verge-ai" })
        let articles = try FeedParser.parse(data: Data(xml.utf8), source: source)

        #expect(articles.count == 1)
        #expect(articles[0].publishedAt == FeedParser.parseDate("2026-12-09T12:00:00Z"))
    }
}
