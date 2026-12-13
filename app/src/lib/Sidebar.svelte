<script lang="ts">
  import { store } from './store.svelte';
  import { CATEGORY_NAMES, CATEGORY_ORDER, relativeTime, type Count } from './feed';
  import Icon from './Icon.svelte';

  let sourcesOpen = $state(true);
  const badge = (c: Count | undefined) => (c && c.total ? (c.unread && c.unread < c.total ? `${c.unread}/${c.total}` : `${c.total}`) : '');
</script>

<aside class="sidebar">
  <header data-tauri-drag-region>
    <div class="mark" data-tauri-drag-region>AI</div>
    <div data-tauri-drag-region>
      <div class="brand" data-tauri-drag-region>AI Brief</div>
      <div class="tag" data-tauri-drag-region>Daily Digest</div>
    </div>
  </header>

  <nav>
    <div class="kicker head">Editions</div>
    {#each CATEGORY_ORDER as cat (cat)}
      {@const active = store.category === cat && !store.sourceId}
      <button class="row" class:active style:--tint="var(--cat-{cat})" onclick={() => store.selectFilter(cat)}
        aria-current={active} title={`${store.counts.categories[cat]?.unread ?? 0} unread of ${store.counts.categories[cat]?.total ?? 0}`}>
        <span class="dot" style:background="var(--cat-{cat})"></span>
        <span class="name">{CATEGORY_NAMES[cat]}</span>
        <span class="count">{badge(store.counts.categories[cat])}</span>
      </button>
    {/each}

    <button class="kicker head toggle" onclick={() => (sourcesOpen = !sourcesOpen)} aria-expanded={sourcesOpen}>
      Publications <span class="chev" class:open={sourcesOpen}>›</span>
    </button>
    {#if sourcesOpen}
      {#each store.enabledSources as src (src.id)}
        {@const active = store.sourceId === src.id}
        {@const error = store.sync?.errors[src.id]}
        <button class="row" class:active style:--tint={src.brandHex} aria-current={active}
          onclick={() => (active ? store.selectFilter(store.category) : store.selectFilter('all', src.id))}>
          <span class="dot" style:background={src.brandHex}></span>
          <span class="name">{src.name}</span>
          {#if error}
            <span class="err" title={`Feed error: ${error}`} aria-label={`Feed error: ${error}`}><Icon name="warning" size={13} /></span>
          {:else}
            <span class="count">{badge(store.counts.sources[src.id])}</span>
          {/if}
        </button>
      {/each}
      <button class="row add" onclick={() => store.openSettings('sources')}><Icon name="plus" size={13} /> Manage / Add RSS</button>
    {/if}
  </nav>

  <footer>
    <span class="dot" class:pulse={store.sync?.syncing} style:background={store.sync?.syncing ? 'var(--glow)' : 'var(--success)'}></span>
    <span class="meta">
      {#if store.sync?.syncing}
        Syncing {store.sync.completed}/{Math.max(store.sync.total, 1)}…
      {:else if store.sync?.finishedAt}
        Updated {relativeTime(store.sync.finishedAt * 1000, store.now)}
      {:else}
        {store.enabledSources.length} RSS feeds
      {/if}
    </span>
    <button class="icon-btn" title="Settings (⌘,)" aria-label="Open Settings" onclick={() => store.openSettings()}><Icon name="settings" /></button>
  </footer>
</aside>

<style>
  .sidebar {
    width: 258px; flex: none; display: flex; flex-direction: column;
    background: var(--sidebar-surface); border-right: 1px solid var(--divider);
  }
  header { display: flex; align-items: center; gap: 12px; padding: 44px 18px 14px; border-bottom: 1px solid var(--divider); }
  .mark {
    width: 34px; height: 34px; border-radius: 8px; display: grid; place-items: center;
    background: linear-gradient(135deg, #162040, #0b1020); color: #f5f2eb; font: 600 15px var(--serif);
  }
  .brand { font: 600 17px var(--serif); }
  .tag { font: italic 12px var(--serif); color: var(--muted); }
  nav { flex: 1; overflow-y: auto; padding: 12px 10px; display: flex; flex-direction: column; gap: 3px; }
  .head { padding: 10px 8px 6px; }
  .toggle { display: flex; justify-content: space-between; background: none; border: 0; text-align: left; margin-top: 10px; }
  .chev { transition: transform var(--dur); font-size: 14px; }
  .chev.open { transform: rotate(90deg); }
  .row {
    position: relative; display: flex; align-items: center; gap: 9px; width: 100%;
    padding: 7px 10px; border: 0; border-radius: var(--r-sm); background: transparent; text-align: left;
    font-size: 13px; color: var(--text-2);
  }
  .row:hover { background: var(--hover); }
  .row.active { background: color-mix(in srgb, var(--tint) 16%, transparent); color: var(--text); font-weight: 600; }
  .row.active::before { content: ''; position: absolute; left: 0; top: 7px; bottom: 7px; width: 3px; border-radius: 2px; background: var(--tint); }
  .name { flex: 1; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .count { font-size: 11px; color: var(--muted); font-variant-numeric: tabular-nums; }
  .err { color: var(--warning); display: inline-flex; }
  .add { color: var(--muted); font-size: 12px; }
  footer { display: flex; align-items: center; gap: 8px; padding: 10px 12px 10px 18px; border-top: 1px solid var(--divider); }
  footer .meta { flex: 1; }
  .pulse { animation: pulse 0.9s ease-in-out infinite alternate; }
  :global([data-reduce-motion]) .pulse { animation: none; }
  @keyframes pulse { to { opacity: 0.35; } }
</style>
