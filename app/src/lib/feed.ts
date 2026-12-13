// Pure feed derivations ported from Swift NewsStore.recomputeDerivedState. No Svelte, no I/O.
import type { BookmarkSnapshot, NewsArticle, NewsCategory, ReaderDocument } from './types';

export type SortOrder = 'latest' | 'labsFirst';
export type LayoutMode = 'magazine' | 'list';
export type Appearance = 'system' | 'light' | 'dark';

export const SORT_LABELS: Record<SortOrder, string> = { latest: 'Latest', labsFirst: 'Labs Priority' };
export const FEED_CATEGORIES = ['modelsAndLabs', 'research', 'industry', 'devOpenSource'] as const;
export const CATEGORY_NAMES: Record<NewsCategory, string> = {
  all: 'All Stories',
  modelsAndLabs: 'Models & Labs',
  research: 'Research',
  industry: 'Industry',
  devOpenSource: 'Dev & Open Source',
  saved: 'Saved',
};
export const CATEGORY_SHORT: Record<NewsCategory, string> = {
  all: 'All', modelsAndLabs: 'Models', research: 'Research', industry: 'Industry', devOpenSource: 'Dev & OSS', saved: 'Saved',
};
export const CATEGORY_ORDER: NewsCategory[] = ['all', ...FEED_CATEGORIES, 'saved'];

export interface Filter {
  category: NewsCategory;
  sourceId: string | null;
  query: string;
  sort: SortOrder;
}

// arXiv posts ~200 items a day; cap per source so All Stories stays balanced.
const capFor = (sourceId: string) => (sourceId === 'arxiv-cs-ai' ? 14 : 25);

const byLatest = (a: NewsArticle, b: NewsArticle) =>
  b.publishedAt.localeCompare(a.publishedAt) || a.title.localeCompare(b.title) || a.id.localeCompare(b.id);

function capPerSource(sorted: NewsArticle[]): NewsArticle[] {
  const seen = new Map<string, number>();
  return sorted.filter((a) => {
    const n = seen.get(a.sourceID) ?? 0;
    seen.set(a.sourceID, n + 1);
    return n < capFor(a.sourceID);
  });
}

export function savedArticles(articles: NewsArticle[], bookmarks: BookmarkSnapshot): NewsArticle[] {
  const live = new Map(articles.map((a) => [a.id, a]));
  return bookmarks.bookmarkedIDs.flatMap((id) => live.get(id) ?? bookmarks.savedArticles[id] ?? []);
}

export function filterArticles(articles: NewsArticle[], bookmarks: BookmarkSnapshot, f: Filter): NewsArticle[] {
  let pool = f.category === 'saved' ? savedArticles(articles, bookmarks) : articles;
  if (f.category !== 'all' && f.category !== 'saved') pool = pool.filter((a) => a.category === f.category);
  if (f.sourceId) pool = pool.filter((a) => a.sourceID === f.sourceId);
  const needle = f.query.trim().toLowerCase();
  if (needle) {
    pool = pool.filter((a) =>
      [a.title, a.summary, a.sourceName, a.author ?? '', ...a.tags].some((s) => s.toLowerCase().includes(needle)),
    );
  }
  pool = [...pool].sort(
    f.sort === 'labsFirst'
      ? (a, b) => Number(b.category === 'modelsAndLabs') - Number(a.category === 'modelsAndLabs') || byLatest(a, b)
      : byLatest,
  );
  return f.category === 'all' && !f.sourceId && !needle ? capPerSource(pool) : pool;
}

export interface Count { total: number; unread: number }

/** Sidebar badges: per category (All uses the same per-source cap as the feed) and per source. */
export function countArticles(articles: NewsArticle[], bookmarks: BookmarkSnapshot, readIds: Set<string>) {
  const categories = {} as Record<NewsCategory, Count>;
  for (const c of CATEGORY_ORDER) categories[c] = { total: 0, unread: 0 };
  const sources: Record<string, Count> = {};
  const bump = (c: Count, a: NewsArticle) => { c.total++; if (!readIds.has(a.id)) c.unread++; };
  for (const a of articles) {
    bump(categories[a.category] ?? (categories[a.category] = { total: 0, unread: 0 }), a);
    bump(sources[a.sourceID] ?? (sources[a.sourceID] = { total: 0, unread: 0 }), a);
  }
  for (const a of capPerSource([...articles].sort(byLatest))) bump(categories.all, a);
  for (const a of savedArticles(articles, bookmarks)) bump(categories.saved, a);
  return { categories, sources };
}

export function relativeTime(iso: string | number, now: number): string {
  const elapsed = Math.floor((now - (typeof iso === 'number' ? iso : Date.parse(iso))) / 1000);
  if (elapsed < 60) return 'Just now';
  const minutes = Math.floor(elapsed / 60);
  if (minutes < 60) return `${minutes}m ago`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours}h ago`;
  const days = Math.floor(hours / 24);
  if (days === 1) return 'Yesterday';
  if (days < 7) return `${days}d ago`;
  if (days < 35) return `${Math.floor(days / 7)}w ago`;
  if (days < 360) return `${Math.floor(days / 30)}mo ago`;
  return `${Math.max(1, Math.floor(days / 365))}y ago`;
}

export const TRANSLATE_LANGUAGES = [
  ['th', 'ไทย'], ['ja', '日本語'], ['zh-Hans', '简体中文'], ['ko', '한국어'], ['fr', 'Français'], ['de', 'Deutsch'], ['es', 'Español'],
] as const;

/** Title plus every translatable text of the document, in a fixed order that `withTranslatedTexts` reverses. Code blocks and captionless images are skipped. */
export function translatableTexts(doc: ReaderDocument): string[] {
  const out = [doc.title];
  for (const b of doc.blocks) {
    if (b.type === 'bulletList') out.push(...b.items);
    else if (b.type === 'image') { if (b.caption) out.push(b.caption); }
    else if (b.type !== 'code') out.push(b.text);
  }
  return out;
}

export function withTranslatedTexts(doc: ReaderDocument, texts: string[]): ReaderDocument {
  let i = 0;
  const next = () => texts[i++];
  const title = next();
  const blocks = doc.blocks.map((b) => {
    if (b.type === 'bulletList') return { ...b, items: b.items.map(next) };
    if (b.type === 'image') return b.caption ? { ...b, caption: next() } : b;
    if (b.type === 'code') return b;
    return { ...b, text: next() };
  });
  return { ...doc, title, blocks };
}
