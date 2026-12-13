<script lang="ts">
  import { store } from './store.svelte';
  import { CATEGORY_NAMES, FEED_CATEGORIES, type Appearance, type LayoutMode } from './feed';
  import type { NewsCategory } from './types';
  import Icon from './Icon.svelte';

  let dialog: HTMLDialogElement;
  let url = $state('');
  let category = $state<NewsCategory>('industry');
  let adding = $state(false);
  let error = $state<string | null>(null);
  let success = $state<string | null>(null);
  let pendingDelete = $state<string | null>(null);

  const themes: [Appearance, string][] = [['system', 'Follow System'], ['light', 'Light'], ['dark', 'Dark']];
  const layouts: [LayoutMode, string][] = [['magazine', 'Magazine'], ['list', 'Editorial List']];

  $effect(() => {
    if (store.settingsOpen && !dialog.open) dialog.showModal();
    else if (!store.settingsOpen && dialog.open) dialog.close();
  });

  async function add(e: SubmitEvent) {
    e.preventDefault();
    if (adding || !url.trim()) return;
    adding = true;
    error = success = null;
    try {
      const source = await store.addSource(url, category);
      url = '';
      success = `Added ${source.name}!`;
    } catch (err) {
      error = String(err); // backend rejects with a user-readable string
    } finally {
      adding = false;
    }
  }
</script>

<dialog bind:this={dialog} onclose={() => (store.settingsOpen = false)} aria-label="Settings">
  <header>
    <b>Settings</b>
    <span class="seg" role="tablist">
      <button role="tab" aria-selected={store.settingsTab === 'appearance'} onclick={() => (store.settingsTab = 'appearance')}>Appearance</button>
      <button role="tab" aria-selected={store.settingsTab === 'sources'} onclick={() => (store.settingsTab = 'sources')}>RSS Sources</button>
    </span>
    <button class="pill icon" aria-label="Close settings" onclick={() => dialog.close()}><Icon name="close" /></button>
  </header>

  <div class="body">
    {#if store.settingsTab === 'appearance'}
      <section>
        <h3 class="kicker">Theme</h3>
        <div class="choices">
          {#each themes as [value, label] (value)}
            <button class="choice" class:selected={store.appearance === value} aria-pressed={store.appearance === value} onclick={() => (store.appearance = value)}>
              <Icon name={value === 'light' ? 'sun' : value === 'dark' ? 'moon' : 'settings'} /> {label}
            </button>
          {/each}
        </div>
      </section>
      <section>
        <h3 class="kicker">Default Feed Layout</h3>
        <div class="choices">
          {#each layouts as [value, label] (value)}
            <button class="choice" class:selected={store.layoutMode === value} aria-pressed={store.layoutMode === value} onclick={() => (store.layoutMode = value)}>
              <Icon name={value === 'magazine' ? 'grid' : 'list'} /> {label}
            </button>
          {/each}
        </div>
      </section>
      <section>
        <h3 class="kicker spread"><label for="font">Reader Typography Size</label><span>{store.readerFontSize} pt</span></h3>
        <input id="font" type="range" min="14" max="23" step="1" bind:value={store.readerFontSize} />
        <p class="preview" style:font-size="{store.readerFontSize}px">The quick brown fox jumps over the lazy dog</p>
      </section>
      <label class="card toggle">
        <div><b>Reduced Motion Mode</b><p class="meta">Disables transitions, shimmer, and spinning indicators.</p></div>
        <input type="checkbox" role="switch" bind:checked={store.reduceMotion} />
      </label>
    {:else}
      <section>
        <h3 class="kicker">Add Custom RSS / Atom Feed</h3>
        <form class="add" onsubmit={add}>
          <label class="field grow">Feed URL
            <input type="text" placeholder="https://example.com/feed.xml" autocomplete="off" spellcheck="false" bind:value={url}
              oninput={() => { error = null; success = null; }} aria-invalid={!!error} />
          </label>
          <label class="field">Category
            <select bind:value={category}>
              {#each FEED_CATEGORIES as c (c)}<option value={c}>{CATEGORY_NAMES[c]}</option>{/each}
            </select>
          </label>
          <button class="pill primary" type="submit" disabled={adding || !url.trim()}>{adding ? 'Checking…' : 'Add Feed'}</button>
        </form>
        <p class="meta">Supports RSS 2.0 and Atom feeds · Validated live before adding</p>
        {#if error}<p class="msg danger" role="alert"><Icon name="warning" size={13} /> {error}</p>
        {:else if success}<p class="msg ok" role="status"><Icon name="check" size={13} /> {success}</p>{/if}
      </section>
      <section>
        <h3 class="kicker">Active & Built-in RSS Feeds ({store.sources.length})</h3>
        <div class="sources">
          {#each store.sources as src (src.id)}
            {@const err = store.sync?.errors[src.id]}
            <div class="card source">
              <span class="dot" style:background={src.brandHex}></span>
              <div class="info">
                <div><b>{src.name}</b> <span class="tag">{src.format.toUpperCase()}</span>{#if src.isCustom}<span class="tag">CUSTOM</span>{/if}</div>
                <div class="meta url">{src.feedURL}</div>
                {#if err}<div class="msg danger small"><Icon name="warning" size={12} /> {err}</div>{/if}
              </div>
              {#if src.isCustom}
                {#if pendingDelete === src.id}
                  <button class="pill danger-btn" onclick={() => { store.removeSource(src.id); pendingDelete = null; }}>Remove</button>
                  <button class="pill" onclick={() => (pendingDelete = null)}>Cancel</button>
                {:else}
                  <button class="icon-btn" title="Remove {src.name}" aria-label="Remove {src.name}" onclick={() => (pendingDelete = src.id)}><Icon name="trash" /></button>
                {/if}
              {/if}
              <input type="checkbox" role="switch" aria-label="Enable {src.name}" checked={src.isEnabled}
                onchange={(e) => store.setSourceEnabled(src.id, e.currentTarget.checked)} />
            </div>
          {/each}
        </div>
      </section>
    {/if}
  </div>
</dialog>

<style>
  dialog {
    width: min(640px, 90vw); height: min(620px, 86vh); padding: 0; display: none; flex-direction: column;
    background: var(--reader-surface); color: var(--text); border: 1px solid var(--border); border-radius: var(--r-lg);
    box-shadow: 0 24px 80px rgb(0 0 0 / 0.35);
  }
  dialog[open] { display: flex; }
  dialog::backdrop { background: rgb(0 0 0 / 0.35); }
  header { display: flex; align-items: center; gap: 16px; padding: 16px 18px; border-bottom: 1px solid var(--divider); }
  header b { font: 600 18px var(--serif); flex: 1; }
  .seg { display: inline-flex; padding: 2px; border-radius: 8px; background: var(--skeleton); }
  .seg button { border: 0; background: none; padding: 4px 14px; border-radius: 6px; font-size: 12px; font-weight: 500; }
  .seg button[aria-selected='true'] { background: var(--elevated); box-shadow: 0 1px 2px rgb(0 0 0 / 0.15); }
  .pill.icon { width: 30px; padding: 0; justify-content: center; }
  .body { flex: 1; overflow-y: auto; padding: 18px 20px 24px; display: flex; flex-direction: column; gap: 22px; user-select: text; -webkit-user-select: text; }
  section { display: flex; flex-direction: column; gap: 10px; }
  h3 { margin: 0; }
  .spread { display: flex; justify-content: space-between; }
  .choices { display: flex; gap: 10px; }
  .choice { flex: 1; display: flex; flex-direction: column; align-items: center; gap: 6px; padding: 12px; border-radius: var(--r-sm); background: var(--card); border: 1px solid var(--border); font-size: 12px; }
  .choice.selected { border: 1.5px solid var(--accent); color: var(--accent); }
  input[type='range'] { accent-color: var(--accent); width: 100%; }
  .preview { margin: 0; padding: 12px; font-family: var(--serif); background: var(--card); border: 1px solid var(--border); border-radius: var(--r-sm); }
  .card { display: flex; align-items: center; gap: 12px; padding: 10px 12px; background: var(--card); border: 1px solid var(--border); border-radius: var(--r-sm); }
  .toggle > div { flex: 1; }
  .toggle p { margin: 2px 0 0; }
  input[type='checkbox'] { accent-color: var(--accent); width: 16px; height: 16px; flex: none; }
  .add { display: flex; align-items: flex-end; gap: 10px; }
  .field { display: flex; flex-direction: column; gap: 4px; font-size: 11px; color: var(--muted); }
  .field.grow { flex: 1; }
  .field input, .field select { height: 30px; padding: 0 10px; border-radius: var(--r-xs); border: 1px solid var(--border); background: var(--card); font-size: 13px; }
  .field input:focus-visible, .field select:focus-visible { border-color: var(--accent); }
  .field input:focus { border-color: var(--accent); }
  .field input[aria-invalid='true'] { border-color: var(--danger); }
  .msg { display: flex; align-items: center; gap: 6px; margin: 0; font-size: 12px; }
  .msg.small { font-size: 11px; }
  .danger { color: var(--danger); }
  .ok { color: var(--success); }
  .sources { display: flex; flex-direction: column; gap: 8px; }
  .info { flex: 1; min-width: 0; }
  .url { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .tag { font-size: 11px; font-weight: 600; letter-spacing: 0.6px; padding: 1px 5px; margin-left: 4px; border-radius: 4px; background: var(--skeleton); color: var(--muted); }
  .danger-btn { color: var(--danger); }
</style>
