<script lang="ts">
  import { store } from './store.svelte';
  import { CATEGORY_ORDER, CATEGORY_SHORT, SORT_LABELS, type SortOrder } from './feed';
  import Card from './Card.svelte';
  import Icon from './Icon.svelte';

  let scroller: HTMLElement;
  const today = $derived(new Date(store.now).toLocaleDateString(undefined, { weekday: 'long', month: 'short', day: 'numeric' }).toUpperCase());
  const isDefaultEdition = $derived(store.category === 'all' && !store.sourceId && !store.searchQuery);
  const isFiltered = $derived(store.category !== 'all' || !!store.sourceId);
  const isDark = $derived(store.appearance === 'dark' || (store.appearance === 'system' && matchMedia('(prefers-color-scheme: dark)').matches));

  // Navigation changes start at the top of the feed, as in Swift's scrollResetKey.
  $effect(() => {
    void [store.category, store.sourceId, store.sortOrder, store.layoutMode];
    if (scroller) scroller.scrollTop = 0;
  });

  function onSearchKey(e: KeyboardEvent) {
    if (e.key !== 'Escape') return;
    e.stopPropagation();
    if (store.searchInput) store.setSearch('');
    else (e.currentTarget as HTMLInputElement).blur();
  }
</script>

<section class="feed">
  <div class="bar" data-tauri-drag-region class:no-sidebar={!store.sidebarVisible}>
    <button class="pill icon" title="Toggle sidebar (⌥⌘S)" aria-label="Toggle sidebar" onclick={() => (store.sidebarVisible = !store.sidebarVisible)}><Icon name="sidebar" /></button>
    {#if store.sidebarVisible}
      <span class="pill crumb">
        {store.sectionTitle}
        {#if isFiltered}<button class="x" aria-label="Clear filter" onclick={() => store.selectFilter('all')}><Icon name="close" size={12} /></button>{/if}
      </span>
    {:else}
      <span class="pill pills">
        {#each CATEGORY_ORDER as cat (cat)}
          <button class:active={store.category === cat && !store.sourceId} style:--cat="var(--cat-{cat})" onclick={() => store.selectFilter(cat)}>{CATEGORY_SHORT[cat]}</button>
        {/each}
      </span>
    {/if}
    <span class="grow" data-tauri-drag-region></span>
    <label class="pill search">
      <Icon name="search" size={13} />
      <input id="search" type="search" placeholder="Search AI news…" autocomplete="off" spellcheck="false"
        value={store.searchInput} oninput={(e) => store.setSearch(e.currentTarget.value)} onkeydown={onSearchKey} />
      {#if store.searchInput}<button class="x" aria-label="Clear search" onclick={() => store.setSearch('')}><Icon name="close" size={12} /></button>{/if}
    </label>
    <span class="pill cluster">
      <label class="sort" title="Sort order">
        <Icon name="sort" size={14} />
        <select bind:value={store.sortOrder} aria-label="Sort order">
          {#each Object.entries(SORT_LABELS) as [value, label] (value)}<option value={value as SortOrder}>{label}</option>{/each}
        </select>
      </label>
      <button class="icon-btn" title={store.layoutMode === 'magazine' ? 'Editorial list' : 'Magazine grid'} aria-label="Toggle layout"
        onclick={() => (store.layoutMode = store.layoutMode === 'magazine' ? 'list' : 'magazine')}>
        <Icon name={store.layoutMode === 'magazine' ? 'list' : 'grid'} />
      </button>
      <button class="icon-btn" title="Toggle appearance" aria-label="Toggle appearance" onclick={() => store.toggleAppearance()}>
        <Icon name={isDark ? 'sun' : 'moon'} />
      </button>
      <button class="icon-btn" title="Refresh (⌘R)" aria-label="Refresh feeds" disabled={store.sync?.syncing} onclick={store.refresh}>
        <span class:spin={store.sync?.syncing}><Icon name="refresh" /></span>
      </button>
    </span>
  </div>

  <div class="scroll" bind:this={scroller}>
    <header class="masthead">
      <div class="meta">
        {today} · {store.filtered.length} stories from {store.enabledSources.length} publications
      </div>
      <div class="title-row">
        <h1>{isDefaultEdition ? 'Today in AI' : store.searchQuery ? `“${store.searchQuery}”` : store.sectionTitle}</h1>
        {#if store.sourceId}<button class="pill" onclick={() => store.selectFilter(store.category)}>Clear Source</button>{/if}
        {#if store.unreadInView > 0}<button class="pill" onclick={() => store.markAllRead()}>Mark All Read</button>{/if}
      </div>
      <div class="rule"></div>
    </header>

    {#if store.coldStart}
      <div class="grid" aria-busy="true" aria-label="Loading stories">
        {#each Array(6) as _, i (i)}
          <div class="skel-card"><div class="skeleton img"></div><div class="skeleton line w40"></div><div class="skeleton line"></div><div class="skeleton line w70"></div></div>
        {/each}
      </div>
    {:else if store.filtered.length === 0}
      <div class="empty">
        <h2>{store.category === 'saved' ? 'No saved stories yet' : 'Nothing matches'}</h2>
        <p>{store.category === 'saved' ? 'Bookmark articles from the feed to build your personal AI reading list.' : 'Try clearing your search query or refreshing the RSS feeds.'}</p>
        <div class="row">
          {#if store.searchQuery || isFiltered}<button class="pill primary" onclick={() => store.clearFilters()}>Clear Filters</button>{/if}
          <button class="pill" onclick={store.refresh}>Refresh RSS</button>
        </div>
      </div>
    {:else}
      <div class:grid={store.layoutMode === 'magazine'} class:list={store.layoutMode === 'list'}>
        {#each store.filtered as article (article.id)}
          <Card {article} list={store.layoutMode === 'list'} />
        {/each}
      </div>
    {/if}
  </div>

  <div class="overlay" aria-live="polite">
    {#if store.undoIds}
      <div class="pill toast">
        <span class="ok"><Icon name="check" size={13} /></span> Marked stories as read
        <button class="link" onclick={() => store.undoMarkAllRead()}>Undo</button>
        <button class="x" aria-label="Dismiss" onclick={() => store.dismissUndo()}><Icon name="close" size={12} /></button>
      </div>
    {/if}
    {#if store.sync?.syncing && !store.coldStart}
      <div class="pill toast">
        <span class="spin accent"><Icon name="refresh" size={13} /></span>
        <span class="meta">Syncing <b>{store.sync.completed}/{Math.max(store.sync.total, 1)}</b></span>
        {#if store.sync.activeSourceName}<span class="meta src">· {store.sync.activeSourceName}</span>{/if}
        <span class="bar-track"><span style:width="{(store.sync.completed / Math.max(store.sync.total, 1)) * 100}%"></span></span>
      </div>
    {:else if store.newStories}
      <div class="pill toast"><span class="ok"><Icon name="check" size={13} /></span> {store.newStories === 1 ? '1 new story' : `${store.newStories} new stories`}</div>
    {/if}
    {#if store.coldStart && store.sync}
      <div class="pill toast">
        <span class="spin accent"><Icon name="refresh" size={13} /></span>
        <span class="meta">Gathering today's stories <b>{store.sync.completed}/{Math.max(store.sync.total, 1)}</b></span>
        {#if store.sync.activeSourceName}<span class="meta src">· {store.sync.activeSourceName}</span>{/if}
      </div>
    {/if}
  </div>
</section>

<style>
  .feed { container-type: inline-size; position: relative; flex: 1; min-width: 340px; display: flex; flex-direction: column; }
  .bar { display: flex; align-items: center; gap: 10px; padding: 12px 24px 10px; min-height: 54px; }
  .bar.no-sidebar { padding-left: 84px; } /* traffic lights */
  .pill.icon { width: 30px; padding: 0; justify-content: center; }
  .crumb { font-weight: 600; max-width: 240px; overflow: hidden; text-overflow: ellipsis; }
  @container (max-width: 560px) { .crumb { display: none; } }
  .pills { padding: 0 3px; gap: 2px; }
  .pills button { border: 0; background: none; padding: 4px 9px; border-radius: 999px; font-size: 12px; color: var(--text-2); }
  .pills button.active { background: color-mix(in srgb, var(--cat) 22%, transparent); color: var(--text); font-weight: 600; }
  .grow { flex: 1; align-self: stretch; }
  .search { width: clamp(140px, 24vw, 260px); }
  .search:focus-within { outline: 2px solid var(--accent); outline-offset: 2px; }
  .search input { flex: 1; min-width: 0; border: 0; background: none; outline: none; }
  .search input::-webkit-search-cancel-button { display: none; }
  .x { display: inline-grid; place-items: center; border: 0; background: none; padding: 2px; color: var(--muted); }
  .cluster { padding: 0 4px; gap: 0; }
  .sort { position: relative; display: inline-grid; place-items: center; width: 30px; height: 30px; border-radius: 999px; }
  .sort:hover { background: var(--hover); }
  .sort select { position: absolute; inset: 0; opacity: 0; }
  .spin { display: inline-flex; animation: spin 1s linear infinite; }
  :global([data-reduce-motion]) .spin { animation: none; }
  @keyframes spin { to { transform: rotate(360deg); } }
  .accent { color: var(--accent); }
  .ok { color: var(--success); display: inline-flex; }

  .scroll { flex: 1; overflow-y: auto; padding: 4px 24px 96px; }
  .masthead { margin-bottom: 20px; }
  .title-row { display: flex; align-items: flex-end; gap: 8px; margin-top: 5px; }
  h1 { flex: 1; margin: 0; font: 600 34px/1.15 var(--serif); letter-spacing: -0.3px; }
  .rule { margin-top: 10px; height: 4px; border-top: 1.5px solid color-mix(in srgb, var(--text) 85%, transparent); border-bottom: 1px solid var(--divider); }
  .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(280px, 1fr)); gap: 20px; }
  .list { display: flex; flex-direction: column; gap: 12px; }

  .skel-card { display: flex; flex-direction: column; gap: 10px; padding-bottom: 16px; background: var(--card); border: 1px solid var(--border); border-radius: var(--r-md); overflow: hidden; }
  .skel-card .img { aspect-ratio: 16 / 9; border-radius: 0; }
  .skel-card .line { height: 12px; margin: 0 14px; }
  .w40 { width: 40%; } .w70 { width: 70%; }
  .skeleton { animation: shimmer 1.2s ease-in-out infinite alternate; }
  :global([data-reduce-motion]) .skeleton { animation: none; }
  @keyframes shimmer { to { opacity: 0.5; } }

  .empty { text-align: center; padding: 56px 24px; background: var(--card); border: 1px solid var(--border); border-radius: var(--r-lg); }
  .empty h2 { margin: 0 0 6px; font: 600 22px var(--serif); }
  .empty p { margin: 0 0 16px; color: var(--text-2); }
  .empty .row { display: flex; gap: 10px; justify-content: center; }

  .overlay { position: absolute; left: 0; right: 0; bottom: 18px; display: flex; flex-direction: column; align-items: center; gap: 8px; pointer-events: none; }
  .toast { pointer-events: auto; height: 34px; padding: 0 14px; box-shadow: 0 6px 24px rgb(0 0 0 / 0.18); animation: rise var(--dur) ease-out; }
  @keyframes rise { from { opacity: 0; transform: translateY(8px); } }
  .toast b { color: var(--text); font-weight: 600; }
  .toast .src { max-width: 160px; overflow: hidden; text-overflow: ellipsis; }
  .link { border: 0; background: none; color: var(--accent); font-weight: 600; padding: 0 4px; }
  .bar-track { width: 64px; height: 3px; border-radius: 2px; background: var(--skeleton); overflow: hidden; }
  .bar-track span { display: block; height: 100%; background: var(--accent); transition: width var(--dur); }
</style>
