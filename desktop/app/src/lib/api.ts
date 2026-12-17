import { invoke } from '@tauri-apps/api/core';
import { listen, type UnlistenFn } from '@tauri-apps/api/event';
import type { BookmarkSnapshot, NewsArticle, NewsCategory, NewsSource, ReaderDocument, Snapshot, SyncStatus } from './types';

/** Loads cached data and starts the first refresh. Safe to call twice (second call just returns state). */
export const bootstrap = () => invoke<Snapshot>('bootstrap');
export const refresh = () => invoke<void>('refresh');
export const loadDocument = (articleId: string) => invoke<ReaderDocument>('load_document', { articleId });
/** On-device translation (Swift sidecar). Same-length result; rejects with a readable message (e.g. language pack missing). */
export const translateTexts = (target: string, texts: string[]) => invoke<string[]>('translate_texts', { target, texts });
/** Returns the stored read-id set (the backend bounds it to 2000). */
export const setRead = (ids: string[], isRead: boolean) => invoke<string[]>('set_read', { ids, isRead });
export const toggleBookmark = (articleId: string) => invoke<BookmarkSnapshot>('toggle_bookmark', { articleId });
export const setSourceEnabled = (sourceId: string, enabled: boolean) => invoke<NewsSource[]>('set_source_enabled', { sourceId, enabled });
/** Rejects with a user-readable string (invalid URL, duplicate, unparseable feed). */
export const addCustomSource = (url: string, category: NewsCategory) => invoke<NewsSource[]>('add_custom_source', { url, category });
export const removeCustomSource = (sourceId: string) => invoke<NewsSource[]>('remove_custom_source', { sourceId });

/** Full merged list, pushed on cold-start commit, refresh end, and metadata enrichment. */
export const onArticles = (f: (a: NewsArticle[]) => void): Promise<UnlistenFn> => listen<NewsArticle[]>('articles', (e) => f(e.payload));
export const onSync = (f: (s: SyncStatus) => void): Promise<UnlistenFn> => listen<SyncStatus>('sync', (e) => f(e.payload));

