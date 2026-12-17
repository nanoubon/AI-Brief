package dev.aibrief

import org.junit.Assert.assertEquals
import org.junit.Test

private class InMemoryPrefsStorage : PrefsStorage {
    val strings = mutableMapOf<String, String>()
    val ints = mutableMapOf<String, Int>()

    override fun getString(key: String): String? = strings[key]

    override fun putString(key: String, value: String) {
        strings[key] = value
    }

    override fun getInt(key: String, default: Int): Int = ints[key] ?: default

    override fun putInt(key: String, value: Int) {
        ints[key] = value
    }
}

class PrefsTest {
    @Test
    fun defaultsWhenEmpty() {
        val store = PrefsStore(InMemoryPrefsStorage())
        assertEquals(
            UserPrefs(
                theme = AppTheme.System,
                sortOrder = SortOrder.Latest,
                readerFontSize = DEFAULT_READER_FONT_SIZE,
            ),
            store.load(),
        )
    }

    @Test
    fun savesAndReloadsAcrossStoreInstances() {
        val storage = InMemoryPrefsStorage()
        val firstRun = PrefsStore(storage)
        firstRun.saveTheme(AppTheme.Dark)
        firstRun.saveSortOrder(SortOrder.LabsFirst)
        firstRun.saveReaderFontSize(21)

        val secondRun = PrefsStore(storage)
        assertEquals(
            UserPrefs(
                theme = AppTheme.Dark,
                sortOrder = SortOrder.LabsFirst,
                readerFontSize = 21,
            ),
            secondRun.load(),
        )
    }

    @Test
    fun clampsFontSizeOnSaveAndLoad() {
        val storage = InMemoryPrefsStorage()
        val store = PrefsStore(storage)

        store.saveReaderFontSize(4)
        assertEquals(MIN_READER_FONT_SIZE, store.load().readerFontSize)

        store.saveReaderFontSize(99)
        assertEquals(MAX_READER_FONT_SIZE, store.load().readerFontSize)

        storage.ints["reader_font_size"] = 2
        assertEquals(MIN_READER_FONT_SIZE, store.load().readerFontSize)

        storage.ints["reader_font_size"] = 48
        assertEquals(MAX_READER_FONT_SIZE, store.load().readerFontSize)
    }

    @Test
    fun unknownStoredValuesFallBackToDefaults() {
        val storage = InMemoryPrefsStorage()
        storage.strings["theme"] = "Sepia"
        storage.strings["sort_order"] = "Random"

        val loaded = PrefsStore(storage).load()
        assertEquals(AppTheme.System, loaded.theme)
        assertEquals(SortOrder.Latest, loaded.sortOrder)
    }
}
