// UI state for the whole app (port of Swift NewsStore's UI half). The backend owns data + I/O.
import { openUrl } from '@tauri-apps/plugin-opener';
import * as api from './api';
import { TRANSLATE_LANGUAGES, CATEGORY_NAMES, countArticles, filterArticles, translatableTexts, withTranslatedTexts, type Appearance, type LayoutMode, type SortOrder } from './feed';
import type { BookmarkSnapshot, NewsArticle, NewsCategory, NewsSource, ReaderDocument, SyncStatus } from './types';

// Same names the Swift app used in UserDefaults.
function pref<T>(key: string, fallback: T, valid: (v: unknown) => boolean = (v) => typeof v === typeof fallback): T {
  try {
    const v = JSON.parse(localStorage.getItem(`anima.${key}`) ?? 'null');
    return v !== null && valid(v) ? (v as T) : fallback;
  } catch {
    return fallback;
  }
}
const save = (key: string, v: unknown) => localStorage.setItem(`anima.${key}`, JSON.stringify(v));
const oneOf = (...xs: string[]) => (v: unknown) => xs.includes(v as string);

class Store {
  // Backend data
  articles = $state.raw<NewsArticle[]>([]);
  sources = $state.raw<NewsSource[]>([]);
  bookmarks = $state.raw<BookmarkSnapshot>({ bookmarkedIDs: [], savedArticles: {} });
  readIds = $state.raw(new Set<string>());
  sync = $state.raw<SyncStatus | null>(null);
  bootstrapped = $state(false);

  // Persisted prefs
  appearance = $state(pref<Appearance>('appearance', 'dark', oneOf('system', 'light', 'dark')));
  layoutMode = $state(pref<LayoutMode>('layoutMode', 'magazine', oneOf('magazine', 'list')));
  sortOrder = $state(pref<SortOrder>('sortOrder', 'latest', oneOf('latest', 'labsFirst')));
  readerFontSize = $state(pref('readerFontSize', 17, (v) => typeof v === 'number' && v >= 14 && v <= 23));
  reduceMotion = $state(pref('reduceMotionOverride', false));
  sidebarVisible = $state(pref('isSidebarVisible', true));

  // Navigation
  category = $state<NewsCategory>('all');
  sourceId = $state<string | null>(null);
  searchInput = $state('');
  searchQuery = $state(''); // debounced copy of searchInput
  selected = $state.raw<NewsArticle | null>(null);
  doc = $state.raw<ReaderDocument | null>(null);
  translated = $state.raw<ReaderDocument | null>(null);
  translating = $state(false);
  translateError = $state<string | null>(null);
  translateTarget = $state(pref('translateTarget', 'th', oneOf(...TRANSLATE_LANGUAGES.map(([c]) => c))));
  loadingReader = $state(false);
  settingsOpen = $state(false);
  settingsTab = $state<'appearance' | 'sources'>('appearance');
  now = $state(Date.now());

  // Toasts
  newStories = $state<number | null>(null);
  undoIds = $state.raw<string[] | null>(null);

  filtered = $derived(
    filterArticles(this.articles, this.bookmarks, { category: this.category, sourceId: this.sourceId, query: this.searchQuery, sort: this.sortOrder }),
  );
  counts = $derived(countArticles(this.articles, this.bookmarks, this.readIds));
  bookmarked = $derived(new Set(this.bookmarks.bookmarkedIDs));
  enabledSources = $derived(this.sources.filter((s) => s.isEnabled));
  brand = $derived(new Map(this.sources.map((s) => [s.id, s.brandHex])));
  unreadInView = $derived(this.filtered.filter((a) => !this.readIds.has(a.id)).length);
  coldStart = $derived(this.articles.length === 0 && (!this.bootstrapped || !this.sync || this.sync.syncing));
  sectionTitle = $derived(this.sources.find((s) => s.id === this.sourceId)?.name ?? CATEGORY_NAMES[this.category]);

  #searchTimer = 0;
  #toastTimer = 0;
  #undoTimer = 0;
  #readerToken = 0;
  #lastFinishedAt: number | null = null;

  constructor() {
    $effect.root(() => {
      $effect(() => save('appearance', this.appearance));
      $effect(() => save('layoutMode', this.layoutMode));
      $effect(() => save('translateTarget', this.translateTarget));
      $effect(() => save('sortOrder', this.sortOrder));
      $effect(() => save('readerFontSize', this.readerFontSize));
      $effect(() => save('reduceMotionOverride', this.reduceMotion));
      $effect(() => save('isSidebarVisible', this.sidebarVisible));
      $effect(() => {
        const root = document.documentElement;
        root.style.colorScheme = this.appearance === 'system' ? 'light dark' : this.appearance;
        root.toggleAttribute('data-reduce-motion', this.reduceMotion);
      });
    });
    setInterval(() => (this.now = Date.now()), 60_000);
  }

  async start() {
    await api.onArticles((a) => (this.articles = a));
    await api.onSync((s) => this.#onSync(s));
    const snap = await api.bootstrap();
    this.articles = snap.articles;
    this.sources = snap.sources;
    this.bookmarks = snap.bookmarks;
    this.readIds = new Set(snap.readIds);
    this.bootstrapped = true;
  }

  #onSync(s: SyncStatus) {
    this.sync = s;
    if (s.syncing) {
      clearTimeout(this.#toastTimer);
      this.newStories = null;
    } else if (s.finishedAt !== this.#lastFinishedAt) {
      this.#lastFinishedAt = s.finishedAt;
      if (s.newStories) {
        this.newStories = s.newStories;
        clearTimeout(this.#toastTimer);
        this.#toastTimer = window.setTimeout(() => (this.newStories = null), 2800);
      }
    }
  }

  refresh = () => api.refresh();

  setSearch(text: string) {
    this.searchInput = text;
    clearTimeout(this.#searchTimer);
    this.#searchTimer = window.setTimeout(() => (this.searchQuery = text), 200);
  }

  selectFilter(category: NewsCategory, sourceId: string | null = null) {
    this.category = category;
    this.sourceId = sourceId;
  }

  clearFilters() {
    this.selectFilter('all');
    clearTimeout(this.#searchTimer);
    this.searchInput = this.searchQuery = '';
  }

  async select(article: NewsArticle) {
    this.selected = article;
    this.doc = this.translated = null;
    this.translateError = null;
    this.loadingReader = true;
    const token = ++this.#readerToken;
    if (!this.readIds.has(article.id)) this.setRead([article.id], true);
    try {
      const doc = await api.loadDocument(article.id);
      if (token === this.#readerToken) this.doc = doc;
    } catch {
      // Leave doc null: the reader shows the summary fallback with "Open original".
    } finally {
      if (token === this.#readerToken) this.loadingReader = false;
    }
  }

  async translate() {
    const doc = this.doc;
    if (!doc || this.translating) return;
    const token = this.#readerToken;
    this.translating = true;
    this.translateError = null;
    try {
      const texts = await api.translateTexts(this.translateTarget, translatableTexts(doc));
      if (token === this.#readerToken) this.translated = withTranslatedTexts(doc, texts);
    } catch (e) {
      if (token === this.#readerToken) this.translateError = String(e);
    } finally {
      this.translating = false;
    }
  }

  closeReader() {
    this.#readerToken++;
    this.selected = this.doc = this.translated = null;
    this.loadingReader = false;
  }

  selectAdjacent(offset: number) {
    const items = this.filtered;
    if (!items.length) return;
    const idx = this.selected ? items.findIndex((a) => a.id === this.selected!.id) : -1;
    if (idx < 0) return void this.select(items[0]);
    const next = Math.min(Math.max(idx + offset, 0), items.length - 1);
    if (next !== idx) this.select(items[next]);
  }

  async setRead(ids: string[], isRead: boolean) {
    this.readIds = new Set(await api.setRead(ids, isRead));
  }

  async toggleBookmark(article: NewsArticle) {
    this.bookmarks = await api.toggleBookmark(article.id);
  }

  markAllRead() {
    const ids = this.filtered.filter((a) => !this.readIds.has(a.id)).map((a) => a.id);
    if (!ids.length) return;
    this.setRead(ids, true);
    this.undoIds = ids;
    clearTimeout(this.#undoTimer);
    this.#undoTimer = window.setTimeout(() => (this.undoIds = null), 4500);
  }

  undoMarkAllRead() {
    clearTimeout(this.#undoTimer);
    if (this.undoIds) this.setRead(this.undoIds, false);
    this.undoIds = null;
  }

  dismissUndo() {
    clearTimeout(this.#undoTimer);
    this.undoIds = null;
  }

  async setSourceEnabled(id: string, enabled: boolean) {
    if (!enabled && this.sourceId === id) this.sourceId = null;
    this.sources = await api.setSourceEnabled(id, enabled);
  }

  /** Throws the backend's user-readable message on rejection. */
  async addSource(url: string, category: NewsCategory) {
    this.sources = await api.addCustomSource(url, category);
    return this.sources[this.sources.length - 1];
  }

  async removeSource(id: string) {
    if (this.sourceId === id) this.sourceId = null;
    this.sources = await api.removeCustomSource(id);
  }

  openSettings(tab: 'appearance' | 'sources' = 'appearance') {
    this.settingsTab = tab;
    this.settingsOpen = true;
  }

  toggleAppearance() {
    const dark = this.appearance === 'dark' || (this.appearance === 'system' && matchMedia('(prefers-color-scheme: dark)').matches);
    this.appearance = dark ? 'light' : 'dark';
  }

  open = (url: string) => openUrl(url);
}


export const store = new Store();
