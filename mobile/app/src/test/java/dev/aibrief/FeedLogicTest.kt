package dev.aibrief

import kotlinx.serialization.encodeToString
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.Instant

// One-to-one port of desktop/app/scripts/feed-check.ts (as of c66bb92; the file is empty at HEAD).
class FeedLogicTest {
    private fun art(
        id: String,
        publishedAt: String = "2026-01-${id.padStart(2, '0')}T00:00:00Z",
        sourceId: String = "s1",
        sourceName: String = "Src",
        category: NewsCategory = NewsCategory.Research,
        tags: List<String> = emptyList(),
    ) = NewsArticle(
        id = id, title = "T $id", summary = "", link = "https://x/$id", publishedAt = publishedAt,
        sourceId = sourceId, sourceName = sourceName, category = category, tags = tags, estimatedReadMinutes = 1,
    )

    private val arxiv = (1..20).map { art("$it", sourceId = "arxiv-cs-ai") }
    private val lab = art("28", category = NewsCategory.ModelsAndLabs, sourceId = "openai", sourceName = "OpenAI", tags = listOf("GPT"))
    private val old = art("27", publishedAt = "2025-01-01T00:00:00Z", category = NewsCategory.ModelsAndLabs, sourceId = "openai")
    private val articles = arxiv + lab + old
    private val none = BookmarkSnapshot()
    private val base = Filter()

    @Test fun feed() {
        val all = filterArticles(articles, none, base)
        assertEquals("arXiv capped at 14 in All Stories", 14 + 2, all.size)
        assertEquals("latest first", "28", all[0].id)
        assertEquals("no cap outside All", 20, filterArticles(articles, none, base.copy(category = NewsCategory.Research)).size)
        assertEquals("search matches tags", "28", filterArticles(articles, none, base.copy(query = "gpt"))[0].id)
        assertEquals("search matches source name", 1, filterArticles(articles, none, base.copy(query = "openai")).size)
        val labsFirst = filterArticles(articles, none, base.copy(sort = SortOrder.LabsFirst))
        assertEquals("labs first, then latest", listOf("28", "27"), labsFirst.take(2).map { it.id })
    }

    @Test fun savedAndCounts() {
        val gone = art("99", sourceId = "removed")
        val bm = BookmarkSnapshot(listOf("28", "99"), mapOf("99" to gone))
        assertEquals("saved keeps archived", listOf("99", "28"),
            filterArticles(articles, bm, base.copy(category = NewsCategory.Saved)).map { it.id })

        val counts = countArticles(articles, bm, setOf("28"))
        assertEquals(Count(16, 15), counts.categories[NewsCategory.All])
        assertEquals(Count(2, 1), counts.categories[NewsCategory.Saved])
        assertEquals(Count(20, 20), counts.sources["arxiv-cs-ai"])
    }

    @Test fun markAllReadTargetsFilteredUnread() {
        val research = filterArticles(articles, none, base.copy(category = NewsCategory.Research))
        val ids = unreadIds(research, setOf("1", "28"))
        assertEquals("only unread in view, not other categories", 19, ids.size)
        assertEquals(false, "1" in ids || "28" in ids)
        val bm = BookmarkSnapshot(listOf("28", "99"), mapOf("99" to art("99", sourceId = "removed")))
        val saved = filterArticles(articles, bm, base.copy(category = NewsCategory.Saved))
        assertEquals("saved view includes archived snapshots", listOf("99"), unreadIds(saved, setOf("28")))
    }

    @Test fun toggleBookmark() {
        val on = toggledBookmark(none, lab)
        assertEquals(listOf("28"), on.bookmarkedIds)
        assertEquals(lab, on.savedArticles["28"])
        assertEquals(none, toggledBookmark(on, lab))
    }

    @Test fun relative() {
        val now = Instant.parse("2026-02-01T00:00:00Z").toEpochMilli()
        assertEquals("Just now", relativeTime("2026-01-31T23:59:30Z", now))
        assertEquals("Yesterday", relativeTime("2026-01-31T00:00:00Z", now))
        assertEquals("3w ago", relativeTime("2026-01-11T00:00:00Z", now))
    }

    @Test fun categoryWireNamesMatchSerialization() {
        for (cat in NewsCategory.entries) {
            val serialized = BridgeJson.encodeToString(cat).trim('"')
            assertEquals(serialized, cat.wireName())
        }
    }

    @Test fun feedHostStripsWwwAndHandlesInvalidUrls() {
        assertEquals("openai.com", feedHost("https://www.openai.com/blog/rss.xml"))
        assertEquals("arxiv.org", feedHost("https://arxiv.org/rss/cs.AI"))
        assertEquals("not a url", feedHost("not a url"))
    }
}
