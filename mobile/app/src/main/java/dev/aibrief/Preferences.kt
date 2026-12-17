package dev.aibrief

import android.content.Context

enum class AppTheme(val label: String) {
    System("System"),
    Light("Light"),
    Dark("Dark"),
}

const val MIN_READER_FONT_SIZE = 14
const val MAX_READER_FONT_SIZE = 23
const val DEFAULT_READER_FONT_SIZE = 17

data class UserPrefs(
    val theme: AppTheme = AppTheme.System,
    val sortOrder: SortOrder = SortOrder.Latest,
    val readerFontSize: Int = DEFAULT_READER_FONT_SIZE,
)

interface PrefsStorage {
    fun getString(key: String): String?
    fun putString(key: String, value: String)
    fun getInt(key: String, default: Int): Int
    fun putInt(key: String, value: Int)
}

class SharedPrefsStorage(context: Context) : PrefsStorage {
    private val prefs = context.getSharedPreferences("aibrief_prefs", Context.MODE_PRIVATE)

    override fun getString(key: String): String? = prefs.getString(key, null)

    override fun putString(key: String, value: String) {
        prefs.edit().putString(key, value).apply()
    }

    override fun getInt(key: String, default: Int): Int = prefs.getInt(key, default)

    override fun putInt(key: String, value: Int) {
        prefs.edit().putInt(key, value).apply()
    }
}

class PrefsStore(private val storage: PrefsStorage) {
    fun load(): UserPrefs {
        val theme = storage.getString(KEY_THEME)
            ?.let { raw -> AppTheme.entries.find { it.name == raw } }
            ?: AppTheme.System
        val sortOrder = storage.getString(KEY_SORT_ORDER)
            ?.let { raw -> SortOrder.entries.find { it.name == raw } }
            ?: SortOrder.Latest
        val fontSize = storage.getInt(KEY_READER_FONT_SIZE, DEFAULT_READER_FONT_SIZE)
            .coerceIn(MIN_READER_FONT_SIZE, MAX_READER_FONT_SIZE)
        return UserPrefs(theme = theme, sortOrder = sortOrder, readerFontSize = fontSize)
    }

    fun saveTheme(theme: AppTheme) {
        storage.putString(KEY_THEME, theme.name)
    }

    fun saveSortOrder(sortOrder: SortOrder) {
        storage.putString(KEY_SORT_ORDER, sortOrder.name)
    }

    fun saveReaderFontSize(size: Int) {
        storage.putInt(KEY_READER_FONT_SIZE, size.coerceIn(MIN_READER_FONT_SIZE, MAX_READER_FONT_SIZE))
    }

    private companion object {
        const val KEY_THEME = "theme"
        const val KEY_SORT_ORDER = "sort_order"
        const val KEY_READER_FONT_SIZE = "reader_font_size"
    }
}
