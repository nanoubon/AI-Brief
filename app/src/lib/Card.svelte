<script lang="ts">
  import { store } from './store.svelte';
  import { CATEGORY_SHORT, relativeTime } from './feed';
  import type { NewsArticle } from './types';
  import Icon from './Icon.svelte';

  let { article, list = false }: { article: NewsArticle; list?: boolean } = $props();
  let imageFailed = $state(false);
  let el: HTMLElement;

  const brand = $derived(store.brand.get(article.sourceID) ?? 'var(--cat-' + article.category + ')');
  const isRead = $derived(store.readIds.has(article.id));
  const isSaved = $derived(store.bookmarked.has(article.id));
  const isSelected = $derived(store.selected?.id === article.id);

  $effect(() => {
    if (isSelected) el.scrollIntoView({ block: 'nearest' });
  });
</script>

<article class="card" class:list class:selected={isSelected} class:read={isRead} bind:this={el}>
  <button class="open" onclick={() => store.select(article)} aria-label={isRead ? article.title : `Unread: ${article.title}`}>
    <div class="thumb" style:--brand={brand}>
      {#if article.imageURL && !imageFailed}
        <img src={article.imageURL} alt="" loading="lazy" onerror={() => (imageFailed = true)} />
      {/if}
      {#if !list}<span class="source-chip"><span class="dot" style:background={brand}></span>{article.sourceName}</span>{/if}
    </div>
    <div class="body">
      <div class="top meta">
        {#if list}
          {#if !isRead}<span class="dot unread" title="Unread"></span>{/if}
          <span class="dot" style:background={brand}></span><span class="src">{article.sourceName}</span> ·
        {/if}
        <span class="cat" style:--cat="var(--cat-{article.category})" style:--cat-text="var(--cat-{article.category}-text)">{CATEGORY_SHORT[article.category]}</span>
        <span class="spacer"></span>
        <span>{relativeTime(article.publishedAt, store.now)}</span>
        {#if list}· <span>{article.estimatedReadMinutes} min</span>{/if}
      </div>
      <h3>{article.title}</h3>
      {#if article.summary}<p>{article.summary}</p>{/if}
      {#if !list}
        <div class="foot meta"><Icon name="book" size={12} /> {article.estimatedReadMinutes} min read <span class="spacer"></span> <span class="read-cta">Read →</span></div>
      {/if}
    </div>
  </button>
  <div class="actions">
    {#if !list && !isRead}<span class="dot unread" title="Unread"></span>{/if}
    <button class="icon-btn read-toggle" title={isRead ? 'Mark as unread' : 'Mark as read'} aria-label={isRead ? 'Mark as unread' : 'Mark as read'}
      onclick={() => store.setRead([article.id], !isRead)}><Icon name={isRead ? 'unread' : 'check'} size={14} /></button>
    <button class="icon-btn" class:active={isSaved} title={isSaved ? 'Remove bookmark' : 'Bookmark'} aria-label={isSaved ? 'Remove bookmark' : 'Bookmark'}
      aria-pressed={isSaved} onclick={() => store.toggleBookmark(article)}><Icon name="bookmark" filled={isSaved} size={14} /></button>
  </div>
</article>

<style>
  .card {
    position: relative; background: var(--card); border: 0.95px solid var(--border); border-radius: var(--r-md);
    overflow: hidden; transition: border-color var(--dur), transform var(--dur);
  }
  .card:hover { border-color: color-mix(in srgb, var(--muted) 55%, transparent); }
  .card.selected { border: 1.5px solid var(--accent); }
  .open { display: flex; flex-direction: column; width: 100%; height: 100%; padding: 0; border: 0; background: none; text-align: left; }
  .thumb {
    position: relative; aspect-ratio: 16 / 9; flex: none; overflow: hidden; border-bottom: 1px solid var(--divider);
    background:
      radial-gradient(circle at 25% 30%, color-mix(in srgb, var(--brand) 55%, transparent), transparent 60%),
      linear-gradient(135deg, color-mix(in srgb, var(--brand) 30%, var(--art-a)), var(--art-b));
  }
  .thumb img { width: 100%; height: 100%; object-fit: cover; }
  .thumb::after { content: ''; position: absolute; inset: 0; background: linear-gradient(transparent 50%, rgb(0 0 0 / 0.42)); }
  .source-chip {
    position: absolute; left: 10px; bottom: 10px; z-index: 1; display: inline-flex; align-items: center; gap: 6px;
    padding: 3px 9px; border-radius: 999px; background: rgb(0 0 0 / 0.45); border: 0.6px solid rgb(255 255 255 / 0.16);
    color: #fff; font-size: 11px; font-weight: 600;
  }
  .body { display: flex; flex-direction: column; gap: 8px; padding: 12px 14px 12px; flex: 1; }
  .top, .foot { display: flex; align-items: center; gap: 6px; }
  .spacer { flex: 1; }
  .cat {
    font-size: 11px; font-weight: 600; letter-spacing: 0.8px; text-transform: uppercase; padding: 2px 7px; border-radius: 999px;
    background: color-mix(in srgb, var(--cat) 14%, transparent); color: var(--cat-text);
  }
  h3 { margin: 0; font: 600 16.5px/1.3 var(--serif); display: -webkit-box; -webkit-line-clamp: 3; line-clamp: 3; -webkit-box-orient: vertical; overflow: hidden; }
  p { margin: 0; color: var(--text-2); font-size: 13px; display: -webkit-box; -webkit-line-clamp: 3; line-clamp: 3; -webkit-box-orient: vertical; overflow: hidden; }
  .read h3 { color: var(--text-2); }
  .foot { margin-top: auto; padding-top: 8px; border-top: 1px solid var(--divider); }
  .read-cta { color: var(--accent); font-weight: 600; }
  .actions {
    position: absolute; top: 8px; right: 8px; display: flex; align-items: center; gap: 2px; padding: 0 2px 0 8px;
    border-radius: 999px; background: color-mix(in srgb, var(--card) 85%, transparent);
  }
  .actions .icon-btn { width: 26px; height: 26px; }
  .read-toggle { display: none; }
  .card:hover .read-toggle, .card:focus-within .read-toggle { display: inline-grid; }
  .unread { background: var(--accent); width: 7px; height: 7px; }

  .list .open { flex-direction: row; gap: 16px; padding: 12px; padding-right: 76px; }
  .list .thumb { width: 132px; aspect-ratio: 4 / 3; border-radius: var(--r-sm); border: 0.75px solid var(--divider); }
  .list .thumb::after { display: none; }
  .list .body { padding: 0; gap: 6px; }
  .list h3 { font-size: 16px; -webkit-line-clamp: 2; line-clamp: 2; }
  .list p { -webkit-line-clamp: 2; line-clamp: 2; }
  .list .actions { top: 50%; transform: translateY(-50%); background: none; }
  .src { color: var(--text-2); font-weight: 600; }
</style>
