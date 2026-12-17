package dev.aibrief

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

// Mirrors desktop/app/src/lib/types.ts (JSON from the bridge; camelCase keys with Swift-style acronyms).

val BridgeJson = Json { ignoreUnknownKeys = true }

@Serializable
enum class NewsCategory {
    @SerialName("all") All,
    @SerialName("modelsAndLabs") ModelsAndLabs,
    @SerialName("research") Research,
    @SerialName("industry") Industry,
    @SerialName("devOpenSource") DevOpenSource,
    @SerialName("saved") Saved,
}

@Serializable
data class NewsSource(
    val id: String,
    val name: String,
    @SerialName("feedURL") val feedUrl: String,
    @SerialName("homepageURL") val homepageUrl: String,
    val format: String,
    val category: NewsCategory,
    val isEnabled: Boolean,
    val isCustom: Boolean,
    val brandHex: String,
)

@Serializable
data class NewsArticle(
    val id: String,
    val title: String,
    val summary: String,
    @SerialName("rawHTMLContent") val rawHtmlContent: String? = null,
    val link: String,
    @SerialName("imageURL") val imageUrl: String? = null,
    val author: String? = null,
    val publishedAt: String, // ISO-8601 UTC, whole seconds
    @SerialName("sourceID") val sourceId: String,
    val sourceName: String,
    val category: NewsCategory,
    val tags: List<String> = emptyList(),
    val estimatedReadMinutes: Int,
)

@Serializable
sealed interface ReaderBlock {
    val id: String

    @Serializable @SerialName("heading")
    data class Heading(override val id: String, val level: Int, val text: String) : ReaderBlock

    @Serializable @SerialName("paragraph")
    data class Paragraph(override val id: String, val text: String) : ReaderBlock

    @Serializable @SerialName("quote")
    data class Quote(override val id: String, val text: String) : ReaderBlock

    @Serializable @SerialName("code")
    data class Code(override val id: String, val text: String) : ReaderBlock

    @Serializable @SerialName("bulletList")
    data class BulletList(override val id: String, val items: List<String>) : ReaderBlock

    @Serializable @SerialName("image")
    data class Image(override val id: String, val url: String, val caption: String? = null) : ReaderBlock
}

@Serializable
data class ReaderDocument(
    val url: String,
    val title: String,
    val byline: String? = null,
    val heroImageUrl: String? = null,
    val blocks: List<ReaderBlock>,
    val wordCount: Int,
    val estimatedReadMinutes: Int,
    val extractionSucceeded: Boolean, // false => show the summary fallback and offer "open original"
)

@Serializable
data class BookmarkSnapshot(
    @SerialName("bookmarkedIDs") val bookmarkedIds: List<String> = emptyList(),
    val savedArticles: Map<String, NewsArticle> = emptyMap(),
)

@Serializable
data class Snapshot(
    val articles: List<NewsArticle>,
    val sources: List<NewsSource>,
    val bookmarks: BookmarkSnapshot,
    val readIds: List<String>,
)

@Serializable
data class SyncStatus(
    val syncing: Boolean,
    val total: Int,
    val completed: Int,
    val activeSourceName: String,
    val errors: Map<String, String> = emptyMap(), // sourceID -> message
    val finishedAt: Long? = null, // unix seconds, set when a refresh completes
    val newStories: Int? = null, // count vs. the list shown before this refresh
)
