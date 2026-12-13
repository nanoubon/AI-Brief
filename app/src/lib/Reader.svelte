<script lang="ts">
  import { store } from './store.svelte';
  import { CATEGORY_SHORT, TRANSLATE_LANGUAGES } from './feed';
  import type { NewsArticle } from './types';
  import Icon from './Icon.svelte';

  let { article }: { article: NewsArticle } = $props();
  let heroFailed = $state(false);

  const original = $derived(store.doc);
  const doc = $derived(store.translated ?? original);
  const brand = $derived(store.brand.get(article.sourceID) ?? `var(--cat-${article.category})`);
  const hero = $derived(article.imageURL ?? doc?.heroImageUrl);
  const isRead = $derived(store.readIds.has(article.id));
  const isSaved = $derived(store.bookmarked.has(article.id));
  const date = $derived(new Date(article.publishedAt).toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' }));
  const firstParagraph = $derived(doc?.blocks.find((b) => b.type === 'paragraph')?.id);
</script>

<aside class="reader" style:--brand={brand} style:--prose="{store.readerFontSize}px">
  <div class="toolbar" data-tauri-drag-region>
    <span class="pill cluster">
      <button class="icon-btn" title="Smaller text" aria-label="Smaller text" disabled={store.readerFontSize <= 14} onclick={() => store.readerFontSize--}>A-</button>
      <button class="icon-btn" title="Larger text" aria-label="Larger text" disabled={store.readerFontSize >= 23} onclick={() => store.readerFontSize++}>A+</button>
    </span>
    <span class="grow" data-tauri-drag-region></span>
    {#if original?.extractionSucceeded}
      <span class="pill cluster">
        <select aria-label="Translate to" bind:value={store.translateTarget} disabled={store.translating} onchange={() => (store.translated = null)}>
          {#each TRANSLATE_LANGUAGES as [code, name] (code)}<option value={code}>{name}</option>{/each}
        </select>
        {#if store.translated}
          <button class="pill" onclick={() => (store.translated = null)}>Show original</button>
        {:else}
          <button class="pill" disabled={store.translating} onclick={() => store.translate()}>{store.translating ? 'Translating…' : 'Translate'}</button>
        {/if}
      </span>
    {/if}
    <button class="pill icon" class:active={isSaved} title={isSaved ? 'Remove bookmark (⌘B)' : 'Bookmark (⌘B)'} aria-label={isSaved ? 'Remove bookmark' : 'Bookmark'} aria-pressed={isSaved}
      onclick={() => store.toggleBookmark(article)}><Icon name="bookmark" filled={isSaved} /></button>
    <button class="pill" title={isRead ? 'Mark as unread' : 'Mark as read'} onclick={() => store.setRead([article.id], !isRead)}>
      <Icon name={isRead ? 'unread' : 'check'} size={13} /> {isRead ? 'Mark unread' : 'Mark read'}
    </button>
    <button class="pill icon" title="Open original in browser" aria-label="Open original in browser" onclick={() => store.open(article.link)}><Icon name="external" /></button>
    <button class="pill icon" title="Close reader (Esc)" aria-label="Close reader" onclick={() => store.closeReader()}><Icon name="close" /></button>
  </div>
  <div class="brand-rule"></div>

  <div class="scroll">
    <div class="content">
      <div class="meta row">
        <span class="dot" style:background={brand}></span><b>{article.sourceName}</b>
        <span class="cat">{CATEGORY_SHORT[article.category]}</span>
        <span class="grow"></span>
        <Icon name="book" size={12} /> {doc?.estimatedReadMinutes ?? article.estimatedReadMinutes} min read
      </div>
      <h1>{store.translated?.title ?? article.title}</h1>
      {#if store.translateError}<p class="notice">{store.translateError}</p>{/if}
      <div class="meta row">
        {#if doc?.byline ?? article.author}<span>By {doc?.byline ?? article.author}</span> ·{/if}
        <span>{date}</span>
      </div>
      {#if hero && !heroFailed}
        <img class="hero" src={hero} alt="" onerror={() => (heroFailed = true)} />
      {/if}
      <hr />

      {#if store.loadingReader}
        <div class="loading" aria-busy="true" aria-label="Loading article">
          {#each [90, 100, 75, 95, 60] as w, i (i)}<div class="skeleton" style:width="{w}%"></div>{/each}
        </div>
      {:else if doc}
        {#if !doc.extractionSucceeded}
          <div class="notice">
            <div>
              <b>Showing RSS Preview</b>
              <p>This publisher renders its full story dynamically, so only the summary is available here.</p>
            </div>
            <button class="pill primary" onclick={() => store.open(article.link)}>Open original</button>
          </div>
        {/if}
        <div class="prose">
          {#each doc.blocks as block (block.id)}
            {#if block.type === 'heading'}
              <svelte:element this={`h${block.level + 1}`}>{block.text}</svelte:element>
            {:else if block.type === 'paragraph'}
              <p class:lead={block.id === firstParagraph}>{block.text}</p>
            {:else if block.type === 'quote'}
              <blockquote>{block.text}</blockquote>
            {:else if block.type === 'code'}
              <pre><code>{block.text}</code></pre>
            {:else if block.type === 'bulletList'}
              <ul>{#each block.items as item, i (i)}<li>{item}</li>{/each}</ul>
            {:else if block.type === 'image'}
              <figure>
                <img src={block.url} alt={block.caption ?? ''} loading="lazy" onerror={(e) => ((e.currentTarget as HTMLElement).parentElement!.hidden = true)} />
                {#if block.caption}<figcaption>{block.caption}</figcaption>{/if}
              </figure>
            {/if}
          {/each}
        </div>
      {:else}
        <div class="notice">
          <div><b>Couldn't load this story</b><p>{article.summary || 'Open the original to read it.'}</p></div>
          <button class="pill primary" onclick={() => store.open(article.link)}>Open original</button>
        </div>
      {/if}

      {#if !store.loadingReader}
        <div class="end"><button class="pill" onclick={() => store.open(article.link)}><Icon name="external" size={13} /> Open original</button></div>
      {/if}
    </div>
  </div>
</aside>

<style>
  .reader { width: clamp(440px, 42vw, 680px); flex: none; display: flex; flex-direction: column; background: var(--reader-surface); border-left: 1px solid var(--divider); animation: slide var(--dur) ease-out; }
  @keyframes slide { from { opacity: 0; transform: translateX(24px); } }
  .toolbar { display: flex; align-items: center; gap: 8px; padding: 12px 18px 10px; min-height: 54px; }
  .grow { flex: 1; align-self: stretch; }
  .cluster { padding: 0 3px; gap: 0; }
  .cluster .icon-btn { font-size: 12px; font-weight: 600; width: 32px; }
  .pill.icon { width: 30px; padding: 0; justify-content: center; }
  .pill.active { color: var(--accent); }
  .brand-rule { height: 1px; background: linear-gradient(90deg, var(--brand) 64px, var(--divider) 64px); }
  .scroll { flex: 1; overflow-y: auto; }
  .content { max-width: 680px; margin: 0 auto; padding: 22px 28px 64px; display: flex; flex-direction: column; gap: 14px; user-select: text; -webkit-user-select: text; cursor: auto; }
  .row { display: flex; align-items: center; gap: 7px; flex-wrap: wrap; }
  .row b { color: var(--text); font-weight: 600; }
  .cat { font-size: 11px; letter-spacing: 1px; font-weight: 600; text-transform: uppercase; color: var(--text-2); }
  h1 { margin: 0; font: 600 31px/1.2 var(--serif); letter-spacing: -0.2px; }
  .hero { width: 100%; max-height: 360px; object-fit: cover; border-radius: var(--r-md); border: 0.9px solid var(--border); }
  hr { width: 100%; border: 0; border-top: 1px solid var(--divider); margin: 4px 0; }
  .loading { display: flex; flex-direction: column; gap: 12px; }
  .loading .skeleton { height: 14px; }
  .notice { display: flex; align-items: center; gap: 14px; padding: 12px 14px; border-radius: var(--r-md); background: var(--card); border: 1px solid color-mix(in srgb, var(--muted) 55%, transparent); }
  .notice p { margin: 2px 0 0; color: var(--text-2); font-size: 12px; }
  .notice > div { flex: 1; }
  .prose { display: flex; flex-direction: column; gap: 16px; font: var(--prose)/1.65 var(--serif); color: var(--text); }
  .prose p { margin: 0; }
  .prose .lead { font-size: calc(var(--prose) * 1.1); }
  .prose :is(h2, h3, h4) { margin: 8px 0 0; font-family: var(--serif); line-height: 1.25; }
  .prose h2 { font-size: 26px; } .prose h3 { font-size: 22px; } .prose h4 { font-size: 19px; }
  blockquote { margin: 0; padding: 12px 16px; border-left: 3px solid var(--brand); border-radius: var(--r-sm); background: color-mix(in srgb, var(--brand) 8%, transparent); font-style: italic; color: var(--text-2); }
  pre { margin: 0; padding: 12px 14px; overflow-x: auto; background: var(--code-bg); border: 0.85px solid var(--divider); border-radius: var(--r-sm); font: 12.5px/1.5 var(--mono); }
  ul { margin: 0; padding-left: 20px; display: flex; flex-direction: column; gap: 8px; }
  li::marker { color: var(--brand); }
  figure { margin: 0; display: flex; flex-direction: column; gap: 6px; }
  figure img { max-width: 100%; border-radius: var(--r-sm); }
  figcaption { font: 12px var(--sans); color: var(--muted); }
  .end { display: flex; justify-content: center; padding-top: 12px; }
</style>
