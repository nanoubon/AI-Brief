package dev.aibrief

import java.net.URI
import java.text.Collator
import java.time.Instant

// Port of desktop/app/src/lib/feed.ts. Pure: no Android, no I/O. Keep the two in step.

enum class SortOrder(val label: String) { Latest("Latest"), LabsFirst("Labs Priority") }

val FEED_CATEGORIES = listOf(
    NewsCategory.ModelsAndLabs,
    NewsCategory.Research,
    NewsCategory.Industry,
    NewsCategory.DevOpenSource,
)

fun NewsCategory.wireName(): String = when (this) {
    NewsCategory.All -> "all"
    NewsCategory.ModelsAndLabs -> "modelsAndLabs"
    NewsCategory.Research -> "research"
    NewsCategory.Industry -> "industry"
    NewsCategory.DevOpenSource -> "devOpenSource"
    NewsCategory.Saved -> "saved"
}

fun feedHost(url: String): String =
    runCatching { URI(url).host?.removePrefix("www.") }.getOrNull()?.takeIf { it.isNotBlank() } ?: url

val CATEGORY_NAMES = mapOf(
    NewsCategory.All to "All Stories",
    NewsCategory.ModelsAndLabs to "Models & Labs",
    NewsCategory.Research to "Research",
    NewsCategory.Industry to "Industry",
    NewsCategory.DevOpenSource to "Dev & Open Source",
    NewsCategory.Saved to "Saved",
)
val CATEGORY_SHORT = mapOf(
    NewsCategory.All to "All",
    NewsCategory.ModelsAndLabs to "Models",
    NewsCategory.Research to "Research",
    NewsCategory.Industry to "Industry",
    NewsCategory.DevOpenSource to "Dev & OSS",
    NewsCategory.Saved to "Saved",
)
val CATEGORY_ORDER = NewsCategory.entries.toList() // all, 4 feed categories, saved

data class Filter(
    val category: NewsCategory = NewsCategory.All,
    val sourceId: String? = null,
    val query: String = "",
    val sort: SortOrder = SortOrder.Latest,
)

data class Count(val total: Int = 0, val unread: Int = 0)
data class Counts(val categories: Map<NewsCategory, Count>, val sources: Map<String, Count>)

// arXiv posts ~200 items a day; cap per source so All Stories stays balanced.
private fun capFor(sourceId: String) = if (sourceId == "arxiv-cs-ai") 14 else 25

private val collator = Collator.getInstance() // stands in for JS localeCompare on the tie-breakers
private val byLatest = Comparator<NewsArticle> { a, b ->
    b.publishedAt.compareTo(a.publishedAt).takeIf { it != 0 }
        ?: collator.compare(a.title, b.title).takeIf { it != 0 }
        ?: collator.compare(a.id, b.id)
}
private val labsFirst = compareByDescending<NewsArticle> { it.category == NewsCategory.ModelsAndLabs }.then(byLatest)

private fun capPerSource(sorted: List<NewsArticle>): List<NewsArticle> {
    val seen = HashMap<String, Int>()
    return sorted.filter { a ->
        val n = seen[a.sourceId] ?: 0
        seen[a.sourceId] = n + 1
        n < capFor(a.sourceId)
    }
}

fun savedArticles(articles: List<NewsArticle>, bookmarks: BookmarkSnapshot): List<NewsArticle> {
    val live = articles.associateBy { it.id }
    return bookmarks.bookmarkedIds.mapNotNull { live[it] ?: bookmarks.savedArticles[it] }
}

fun filterArticles(articles: List<NewsArticle>, bookmarks: BookmarkSnapshot, f: Filter): List<NewsArticle> {
    var pool = if (f.category == NewsCategory.Saved) savedArticles(articles, bookmarks) else articles
    if (f.category != NewsCategory.All && f.category != NewsCategory.Saved) pool = pool.filter { it.category == f.category }
    if (f.sourceId != null) pool = pool.filter { it.sourceId == f.sourceId }
    val needle = f.query.trim().lowercase()
    if (needle.isNotEmpty()) {
        pool = pool.filter { a ->
            (listOf(a.title, a.summary, a.sourceName, a.author.orEmpty()) + a.tags).any { it.lowercase().contains(needle) }
        }
    }
    pool = pool.sortedWith(if (f.sort == SortOrder.LabsFirst) labsFirst else byLatest)
    return if (f.category == NewsCategory.All && f.sourceId == null && needle.isEmpty()) capPerSource(pool) else pool
}

/** Mark All Read targets: the unread articles of the current (filtered) view, as desktop markAllRead. */
fun unreadIds(view: List<NewsArticle>, readIds: Set<String>): List<String> = view.filter { it.id !in readIds }.map { it.id }

/** Optimistic local copy of the bridge's toggle_bookmark; the bridge's reply replaces it. */
fun toggledBookmark(b: BookmarkSnapshot, a: NewsArticle): BookmarkSnapshot =
    if (a.id in b.bookmarkedIds) BookmarkSnapshot(b.bookmarkedIds - a.id, b.savedArticles - a.id)
    else BookmarkSnapshot(b.bookmarkedIds + a.id, b.savedArticles + (a.id to a))

/** Badges: per category (All uses the same per-source cap as the feed) and per source. */
fun countArticles(articles: List<NewsArticle>, bookmarks: BookmarkSnapshot, readIds: Set<String>): Counts {
    val categories = CATEGORY_ORDER.associateWithTo(LinkedHashMap()) { Count() }
    val sources = HashMap<String, Count>()
    fun Count.bump(a: NewsArticle) = Count(total + 1, if (a.id in readIds) unread else unread + 1)
    for (a in articles) {
        categories[a.category] = (categories[a.category] ?: Count()).bump(a)
        sources[a.sourceId] = (sources[a.sourceId] ?: Count()).bump(a)
    }
    var all = Count()
    for (a in capPerSource(articles.sortedWith(byLatest))) all = all.bump(a)
    categories[NewsCategory.All] = all
    var saved = Count()
    for (a in savedArticles(articles, bookmarks)) saved = saved.bump(a)
    categories[NewsCategory.Saved] = saved
    return Counts(categories, sources)
}

fun relativeTime(iso: String, nowMillis: Long) = relativeTime(Instant.parse(iso).toEpochMilli(), nowMillis)

fun relativeTime(thenMillis: Long, nowMillis: Long): String {
    val elapsed = Math.floorDiv(nowMillis - thenMillis, 1000L)
    if (elapsed < 60) return "Just now"
    val minutes = elapsed / 60
    if (minutes < 60) return "${minutes}m ago"
    val hours = minutes / 60
    if (hours < 24) return "${hours}h ago"
    val days = hours / 24
    if (days == 1L) return "Yesterday"
    if (days < 7) return "${days}d ago"
    if (days < 35) return "${days / 7}w ago"
    if (days < 360) return "${days / 30}mo ago"
    return "${maxOf(1, days / 365)}y ago"
}
