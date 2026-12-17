// Mirrors core/src/models.rs and app/src-tauri/src/lib.rs. JSON keys are camelCase with Swift-style acronyms.
export type NewsCategory = 'all' | 'modelsAndLabs' | 'research' | 'industry' | 'devOpenSource' | 'saved';
export type FeedFormat = 'rss' | 'atom';

export interface NewsSource {
  id: string;
  name: string;
  feedURL: string;
  homepageURL: string;
  format: FeedFormat;
  category: NewsCategory;
  isEnabled: boolean;
  isCustom: boolean;
  brandHex: string;
}

export interface NewsArticle {
  id: string;
  title: string;
  summary: string;
  rawHTMLContent?: string;
  link: string;
  imageURL?: string;
  author?: string;
  publishedAt: string; // ISO-8601 UTC
  sourceID: string;
  sourceName: string;
  category: NewsCategory;
  tags: string[];
  estimatedReadMinutes: number;
}

export type ReaderBlock =
  | { type: 'heading'; id: string; level: 1 | 2 | 3; text: string }
  | { type: 'paragraph'; id: string; text: string }
  | { type: 'quote'; id: string; text: string }
  | { type: 'code'; id: string; text: string }
  | { type: 'bulletList'; id: string; items: string[] }
  | { type: 'image'; id: string; url: string; caption: string | null };

export interface ReaderDocument {
  url: string;
  title: string;
  byline: string | null;
  heroImageUrl: string | null;
  blocks: ReaderBlock[];
  wordCount: number;
  estimatedReadMinutes: number;
  extractionSucceeded: boolean; // false => show the summary fallback and offer "open original"
}

export interface BookmarkSnapshot {
  bookmarkedIDs: string[];
  savedArticles: Record<string, NewsArticle>;
}

export interface Snapshot {
  articles: NewsArticle[];
  sources: NewsSource[];
  bookmarks: BookmarkSnapshot;
  readIds: string[];
}

export interface SyncStatus {
  syncing: boolean;
  total: number;
  completed: number;
  activeSourceName: string;
  errors: Record<string, string>; // sourceID -> message
  finishedAt: number | null; // unix seconds, set when a refresh completes
  newStories: number | null; // count vs. the list shown before this refresh
}
