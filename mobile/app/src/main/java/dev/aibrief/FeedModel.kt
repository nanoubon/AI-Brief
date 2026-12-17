package dev.aibrief

import android.app.Application
import android.util.Log
import android.widget.Toast
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import uniffi.aibrief_bridge.Bridge
import uniffi.aibrief_bridge.SyncListener
import java.io.File

private const val TAG = "AIBrief"

/**
 * One Bridge per process, like the desktop backend per app run. Tying it to the ViewModel made every
 * finished-then-relaunched activity build a new Bridge whose bootstrap started a second sync.
 * Lives until the process dies; never closed.
 */
object Backend {
    private var bridge: Bridge? = null
    // StateFlow drops equal values, so the bridge's repeated identical SyncStatus (one per SourceStarted) is collapsed here.
    val articles = MutableStateFlow<List<NewsArticle>?>(null)
    val sync = MutableStateFlow<SyncStatus?>(null)

    /** Call off the main thread. */
    @Synchronized
    fun bridge(app: Application): Bridge = bridge ?: run {
        TlsInit.init(app)
        Bridge(File(app.filesDir, "AIBrief").absolutePath).also { b ->
            b.setListener(object : SyncListener {
                override fun onArticles(json: String) {
                    articles.value = BridgeJson.decodeFromString(json)
                }

                override fun onSync(json: String) {
                    sync.value = BridgeJson.decodeFromString(json)
                }
            })
            bridge = b
        }
    }
}

/** UI state (port of desktop store.svelte.ts). Bridge calls run on IO; state is written on main. */
class FeedModel(private val app: Application) : AndroidViewModel(app) {
    // Backend data
    var articles by mutableStateOf(emptyList<NewsArticle>()); private set
    var sources by mutableStateOf(emptyList<NewsSource>()); private set
    var bookmarks by mutableStateOf(BookmarkSnapshot()); private set
    var readIds by mutableStateOf(emptySet<String>()); private set
    var sync by mutableStateOf<SyncStatus?>(null); private set
    var bootstrapped by mutableStateOf(false); private set

    private val prefs = PrefsStore(SharedPrefsStorage(app))
    private val initialPrefs = prefs.load()

    // Navigation / prefs
    var category by mutableStateOf(NewsCategory.All); private set
    var sourceId by mutableStateOf<String?>(null); private set
    var searchInput by mutableStateOf(""); private set
    private var searchQuery by mutableStateOf("") // debounced copy of searchInput
    private var _theme by mutableStateOf(initialPrefs.theme)
    val theme: AppTheme get() = _theme
    private var _sortOrder by mutableStateOf(initialPrefs.sortOrder)
    val sortOrder: SortOrder get() = _sortOrder
    private var _readerFontSize by mutableIntStateOf(initialPrefs.readerFontSize)
    val readerFontSize: Int get() = _readerFontSize
    var settingsOpen by mutableStateOf(false); private set
    private var _customSourceUrl by mutableStateOf("")
    val customSourceUrl: String get() = _customSourceUrl
    private var _customSourceCategory by mutableStateOf(NewsCategory.Industry)
    val customSourceCategory: NewsCategory get() = _customSourceCategory
    var addingSource by mutableStateOf(false); private set
    var addSourceError by mutableStateOf<String?>(null); private set
    var settingsNotice by mutableStateOf<String?>(null); private set
    var selected by mutableStateOf<NewsArticle?>(null); private set
    var doc by mutableStateOf<ReaderDocument?>(null); private set
    var loadingReader by mutableStateOf(false); private set
    var newStories by mutableStateOf<Int?>(null); private set
    var now by mutableLongStateOf(System.currentTimeMillis()); private set
    var undoIds by mutableStateOf<List<String>?>(null); private set // last Mark All Read, undoable for 4.5 s

    val filtered by derivedStateOf { filterArticles(articles, bookmarks, Filter(category, sourceId, searchQuery, sortOrder)) }
    val counts by derivedStateOf { countArticles(articles, bookmarks, readIds) }
    val unreadInView by derivedStateOf { unreadIds(filtered, readIds) }
    val enabledSources by derivedStateOf { sources.filter { it.isEnabled } }
    val coldStart by derivedStateOf { articles.isEmpty() && (!bootstrapped || sync?.syncing != false) }

    private suspend fun <T> io(block: suspend (Bridge) -> T): T = withContext(Dispatchers.IO) { block(Backend.bridge(app)) }

    private var searchJob: Job? = null
    private var toastJob: Job? = null
    private var readerJob: Job? = null
    private var undoJob: Job? = null
    private val writes = Mutex() // IO is multi-threaded: serialize writes so the last bridge reply is the newest state
    private var watchingSync = false // a ViewModel created after a sync finished must not replay its toast

    init {
        viewModelScope.launch {
            // bootstrap() starts the first refresh only once per Bridge, i.e. once per process.
            val snap = io { BridgeJson.decodeFromString<Snapshot>(it.bootstrap()) }
            if (articles.isEmpty()) articles = snap.articles
            sources = snap.sources
            bookmarks = snap.bookmarks
            readIds = snap.readIds.toSet()
            bootstrapped = true
        }
        viewModelScope.launch { Backend.articles.filterNotNull().collect { articles = it } }
        viewModelScope.launch { Backend.sync.filterNotNull().collect(::onSync) }
        viewModelScope.launch {
            while (true) {
                delay(60_000)
                now = System.currentTimeMillis()
            }
        }
    }

    private fun onSync(s: SyncStatus) {
        sync = s
        Log.i(TAG, if (s.syncing) "sync: ${s.completed}/${s.total} ${s.activeSourceName}" else "sync: done, ${s.errors.size} failed ${s.errors}")
        if (s.syncing) {
            watchingSync = true
            toastJob?.cancel()
            newStories = null
        } else if (watchingSync) {
            watchingSync = false
            if (s.newStories != null && s.newStories > 0) {
                newStories = s.newStories
                toastJob?.cancel()
                toastJob = viewModelScope.launch { delay(2800); newStories = null }
            }
        }
    }

    fun refresh() {
        if (sync?.syncing == true) return // desktop disables Refresh while syncing; a restart would abort the running sync
        viewModelScope.launch { io { it.refresh() } }
    }

    fun setSearch(text: String) {
        searchInput = text
        searchJob?.cancel()
        searchJob = viewModelScope.launch { delay(200); searchQuery = text }
    }

    fun selectFilter(category: NewsCategory, sourceId: String? = null) {
        this.category = category
        this.sourceId = sourceId
    }

    fun clearFilters() {
        selectFilter(NewsCategory.All)
        searchJob?.cancel()
        searchInput = ""
        searchQuery = ""
    }

    fun select(article: NewsArticle) {
        selected = article
        doc = null
        loadingReader = true
        if (article.id !in readIds) setRead(listOf(article.id), true)
        readerJob?.cancel()
        readerJob = viewModelScope.launch {
            doc = try {
                io { BridgeJson.decodeFromString<ReaderDocument>(it.loadDocument(article.id)) }
            } catch (e: Exception) {
                if (e is kotlinx.coroutines.CancellationException) throw e
                Log.w(TAG, "loadDocument failed", e)
                null // the reader shows the summary fallback with "Open original"
            }
            loadingReader = false
        }
    }

    fun closeReader() {
        readerJob?.cancel()
        selected = null
        doc = null
        loadingReader = false
    }

    /** Optimistic; the bridge's reply (the full read-id list) replaces it. On failure only these ids roll back. */
    fun setRead(ids: List<String>, isRead: Boolean) {
        val before = readIds
        readIds = if (isRead) readIds + ids else readIds - ids.toSet()
        viewModelScope.launch {
            try {
                readIds = write { BridgeJson.decodeFromString<List<String>>(it.setRead(ids, isRead)) }.toSet()
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                readIds = readIds - ids.toSet() + ids.filter { it in before }
                fail("Couldn't update read state", e)
            }
        }
    }

    fun toggleBookmark(article: NewsArticle) {
        bookmarks = toggledBookmark(bookmarks, article)
        viewModelScope.launch {
            try {
                bookmarks = write { BridgeJson.decodeFromString(it.toggleBookmark(article.id)) }
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                bookmarks = toggledBookmark(bookmarks, article)
                fail("Couldn't update bookmark", e)
            }
        }
    }

    fun markAllRead() {
        val ids = unreadInView
        if (ids.isEmpty()) return
        setRead(ids, true)
        undoIds = ids
        undoJob?.cancel()
        undoJob = viewModelScope.launch { delay(4500); undoIds = null }
    }

    fun undoMarkAllRead() {
        undoIds?.let { setRead(it, false) }
        dismissUndo()
    }

    fun setTheme(value: AppTheme) {
        _theme = value
        prefs.saveTheme(value)
    }

    fun setSortOrder(value: SortOrder) {
        _sortOrder = value
        prefs.saveSortOrder(value)
    }

    fun setReaderFontSize(size: Int) {
        val clamped = size.coerceIn(MIN_READER_FONT_SIZE, MAX_READER_FONT_SIZE)
        _readerFontSize = clamped
        prefs.saveReaderFontSize(clamped)
    }

    fun openSettings() {
        settingsOpen = true
    }

    fun closeSettings() {
        settingsOpen = false
        addSourceError = null
    }

    fun consumeSettingsNotice() {
        settingsNotice = null
    }

    fun setCustomSourceUrl(url: String) {
        _customSourceUrl = url
        addSourceError = null
    }

    fun setCustomSourceCategory(category: NewsCategory) {
        _customSourceCategory = category
    }

    fun setSourceEnabled(sourceId: String, enabled: Boolean) {
        val prev = sources.find { it.id == sourceId } ?: return
        if (prev.isEnabled == enabled) return
        sources = sources.map { if (it.id == sourceId) it.copy(isEnabled = enabled) else it }
        if (!enabled && this.sourceId == sourceId) {
            this.sourceId = null
        }
        viewModelScope.launch {
            try {
                val updated = write { BridgeJson.decodeFromString<List<NewsSource>>(it.setSourceEnabled(sourceId, enabled)) }
                sources = updated
                clearDisabledSourceFilter(updated)
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                sources = sources.map { if (it.id == sourceId) it.copy(isEnabled = prev.isEnabled) else it }
                fail("Couldn't update source", e)
            }
        }
    }

    fun addCustomSource() {
        if (addingSource) return
        val url = customSourceUrl.trim()
        if (url.isEmpty()) {
            addSourceError = "Please enter a valid http:// or https:// RSS/Atom URL."
            return
        }
        addingSource = true
        addSourceError = null
        val existingIds = sources.mapTo(HashSet()) { it.id }
        val category = customSourceCategory
        viewModelScope.launch {
            try {
                // Network validation can take seconds; don't hold the short write mutex across it.
                val updated = io { BridgeJson.decodeFromString<List<NewsSource>>(it.addCustomSource(url, category.wireName())) }
                sources = updated
                _customSourceUrl = ""
                val added = updated.firstOrNull { it.id !in existingIds } ?: updated.lastOrNull()
                settingsNotice = added?.let { "Added ${it.name}" } ?: "Source added"
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                Log.w(TAG, "addCustomSource failed", e)
                addSourceError = e.message?.takeIf { it.isNotBlank() } ?: "Couldn't add source"
            } finally {
                addingSource = false
            }
        }
    }

    fun removeCustomSource(source: NewsSource) {
        if (!source.isCustom) return
        sources = sources.filterNot { it.id == source.id }
        if (this.sourceId == source.id) {
            this.sourceId = null
        }
        viewModelScope.launch {
            try {
                val updated = write { BridgeJson.decodeFromString<List<NewsSource>>(it.removeCustomSource(source.id)) }
                sources = updated
                clearDisabledSourceFilter(updated)
                settingsNotice = "Removed ${source.name}"
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                if (sources.none { it.id == source.id }) {
                    sources = sources + source
                }
                fail("Couldn't remove source", e)
            }
        }
    }

    private fun clearDisabledSourceFilter(list: List<NewsSource>) {
        val current = sourceId ?: return
        if (list.none { it.id == current && it.isEnabled }) {
            sourceId = null
        }
    }

    fun dismissUndo() {
        undoJob?.cancel()
        undoIds = null
    }

    private suspend fun <T> write(block: (Bridge) -> T): T = writes.withLock { io(block) }

    private fun fail(message: String, e: Exception) {
        Log.e(TAG, message, e)
        Toast.makeText(app, message, Toast.LENGTH_SHORT).show()
    }
}
