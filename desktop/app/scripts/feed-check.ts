// Self-check for src/lib/feed.ts. Run: node scripts/feed-check.ts (Node 22.18+ strips types).
import assert from 'node:assert/strict';
import { countArticles, filterArticles, relativeTime } from '../src/lib/feed.ts';
import type { NewsArticle } from '../src/lib/types.ts';

const art = (id: string, over: Partial<NewsArticle> = {}): NewsArticle => ({
  id, title: `T ${id}`, summary: '', link: `https://x/${id}`, publishedAt: `2026-01-${id.padStart(2, '0')}T00:00:00Z`,
  sourceID: 's1', sourceName: 'Src', category: 'research', tags: [], estimatedReadMinutes: 1, ...over,
});

const arxiv = Array.from({ length: 20 }, (_, i) => art(String(i + 1), { sourceID: 'arxiv-cs-ai' }));
const lab = art('28', { category: 'modelsAndLabs', sourceID: 'openai', sourceName: 'OpenAI', tags: ['GPT'] });
const old = art('27', { publishedAt: '2025-01-01T00:00:00Z', category: 'modelsAndLabs', sourceID: 'openai' });
const articles = [...arxiv, lab, old];
const none = { bookmarkedIDs: [], savedArticles: {} };
const base = { category: 'all' as const, sourceId: null, query: '', sort: 'latest' as const };

const all = filterArticles(articles, none, base);
assert.equal(all.length, 14 + 2, 'arXiv capped at 14 in All Stories');
assert.equal(all[0].id, '28', 'latest first');
assert.equal(filterArticles(articles, none, { ...base, category: 'research' }).length, 20, 'no cap outside All');
assert.equal(filterArticles(articles, none, { ...base, query: 'gpt' })[0].id, '28', 'search matches tags');
assert.equal(filterArticles(articles, none, { ...base, query: 'openai' }).length, 1, 'search matches source name');
const labsFirst = filterArticles(articles, none, { ...base, sort: 'labsFirst' });
assert.deepEqual(labsFirst.slice(0, 2).map((a) => a.id), ['28', '27'], 'labs first, then latest');

const gone = art('99', { sourceID: 'removed' });
const bm = { bookmarkedIDs: ['28', '99'], savedArticles: { '99': gone } };
assert.deepEqual(filterArticles(articles, bm, { ...base, category: 'saved' }).map((a) => a.id), ['99', '28'], 'saved keeps archived');

const counts = countArticles(articles, bm, new Set(['28']));
assert.deepEqual(counts.categories.all, { total: 16, unread: 15 });
assert.deepEqual(counts.categories.saved, { total: 2, unread: 1 });
assert.deepEqual(counts.sources['arxiv-cs-ai'], { total: 20, unread: 20 });

const now = Date.parse('2026-02-01T00:00:00Z');
assert.equal(relativeTime('2026-01-31T23:59:30Z', now), 'Just now');
assert.equal(relativeTime('2026-01-31T00:00:00Z', now), 'Yesterday');
assert.equal(relativeTime('2026-01-11T00:00:00Z', now), '3w ago');
console.log('feed-check: ok');
