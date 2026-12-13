<script lang="ts">
  import { onMount } from 'svelte';
  import { store } from './lib/store.svelte';
  import { CATEGORY_ORDER } from './lib/feed';
  import Sidebar from './lib/Sidebar.svelte';
  import Feed from './lib/Feed.svelte';
  import Reader from './lib/Reader.svelte';
  import Settings from './lib/Settings.svelte';

  let error = $state<string | null>(null);
  onMount(() => void store.start().catch((e) => (error = String(e))));

  const focusSearch = () => document.getElementById('search')?.focus();

  // Mirrors the Swift menu commands in AIBriefApp.swift, plus j/k and arrows.
  function onKey(e: KeyboardEvent) {
    const typing = e.target instanceof Element && e.target.closest('input, select, textarea');
    if (e.metaKey) {
      const digit = /^Digit[1-6]$/.test(e.code) ? Number(e.code.slice(5)) : 0;
      const action =
        e.key === ',' ? () => store.openSettings()
        : store.settingsOpen ? null
        : e.altKey && e.code === 'KeyS' ? () => (store.sidebarVisible = !store.sidebarVisible)
        : e.key === 'r' ? store.refresh
        : e.key === 'f' ? focusSearch
        : e.key === ']' ? () => store.selectAdjacent(1)
        : e.key === '[' ? () => store.selectAdjacent(-1)
        : e.key === 'b' && store.selected ? () => store.toggleBookmark(store.selected!)
        : digit ? () => store.selectFilter(CATEGORY_ORDER[digit - 1])
        : null;
      if (action) {
        e.preventDefault();
        action();
      }
      return;
    }
    if (typing || store.settingsOpen || e.ctrlKey || e.altKey) return;
    const action =
      e.key === 'j' || e.key === 'ArrowDown' ? () => store.selectAdjacent(1)
      : e.key === 'k' || e.key === 'ArrowUp' ? () => store.selectAdjacent(-1)
      : e.key === '/' ? focusSearch
      : e.key === 'Escape' && store.selected ? () => store.closeReader()
      : null;
    if (action) {
      e.preventDefault();
      action();
    }
  }
</script>

<svelte:window onkeydown={onKey} />

<main>
  {#if store.sidebarVisible}<Sidebar />{/if}
  <Feed />
  {#if store.selected}
    {#key store.selected.id}<Reader article={store.selected} />{/key}
  {/if}
</main>
<Settings />
{#if error}<div class="fatal" role="alert">Couldn't start: {error}</div>{/if}

<style>
  main { display: flex; height: 100%; }
  .fatal { position: fixed; left: 50%; top: 16px; transform: translateX(-50%); padding: 8px 14px; border-radius: 999px; background: var(--danger); color: #fff; font-size: 12px; }
</style>
