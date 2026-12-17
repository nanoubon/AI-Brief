# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

AI Brief: a desktop news reader that aggregates AI-lab RSS/Atom feeds and extracts article text into a native reader. Rust core + Tauri v2 shell + Svelte 5/TypeScript frontend. (Rewritten from a SwiftUI app; the Swift version is in git history at `e6fdcb2`. On-device translation lives in a tiny Swift sidecar, `translator/`, because Apple's engines are Swift-only.)

## Layout

- **`desktop/`**: the whole current app (Cargo workspace root). All paths below are relative to it.
- **`mobile/`**: reserved for the mobile app; empty for now.

## Commands

Run these from `desktop/`. Rust is installed via keg-only rustup, so put it on PATH first:

```bash
cd desktop
export PATH="/opt/homebrew/opt/rustup/bin:$PATH"
cargo test --workspace                     # core tests (ported from the Swift suite)
cargo test -p aibrief-core --test feed     # one test file (feed, html, reader, store, real_data)
cargo test -p aibrief-core --test feed <name>        # one test by name substring
cargo run --release --example sync -p aibrief-core   # live fetch of all default sources
cargo run --example readerdump -p aibrief-core -- <dir>  # dump extractor output for <dir>/NAME.html + NAME.url pages
cd app && npm install
npm run check && npm run build             # frontend type check + build
node scripts/feed-check.ts                 # assert self-check for src/lib/feed.ts
AIBRIEF_DATA_DIR=/tmp/aibrief-data npx tauri dev     # run the app against a COPY of the data
sh translator/build.sh                     # Swift translation sidecar -> app/src-tauri/binaries (needs Xcode CLT, run before tauri dev/build)
npx tauri build                            # release .app / .dmg
```

`AIBRIEF_DATA_DIR` overrides the data folder (default `~/Library/Application Support/AIBrief/`). Copy the real folder first when testing so dev runs can't modify real bookmarks or read state.

## Architecture

- **`core/`** (`aibrief-core`, no UI): `models` (serde types, camelCase JSON with Swift-style acronyms like `sourceID`, `feedURL`, so existing data files load unchanged), `feed` (quick-xml RSS/Atom state machine; edge cases are pinned by tests), `aggregator` (concurrent fetch, `deduplicate_and_sort`, `merge`), `reader` (DOM walk over scraper; noise tags are stripped as text before parsing), `enrich` (og:image/description), `store` (JSON files), `html` (entity/URL helpers; `stable_article_id` = FNV-1a over the canonical URL), `sources` (built-in feeds).
- **`app/src-tauri/`**: the Tauri shell. Backend owns data and I/O (sync, persistence, reader extraction) and pushes `articles` and `sync` events; commands are listed in `lib.rs`.
- **`translator/`**: one-file Swift CLI (Apple Translation, macOS 26+). stdin `{target, texts}` -> stdout `{texts}` or `{error}`. Bundled via `externalBin`; the `translate_texts` command in `lib.rs` spawns it.
- **`app/src/`**: Svelte frontend. It owns UI state and derived views (`lib/store.svelte.ts`, `lib/feed.ts`). The contract with the backend is `lib/types.ts` + `lib/api.ts`; keep them in step with `core/src/models.rs` and `lib.rs`. UI prefs live in `localStorage` (`anima.*` keys).

## Gotchas

- Article ids must match the Swift algorithm (existing bookmarks/read ids depend on it). Test vectors in `core/tests/html.rs` came from the real Swift code.
- JSON dates are ISO-8601 whole seconds; do not emit fractional seconds.
- Futures spawned on the Tauri runtime must own their data; borrowing through closures hits rustc's "Send is not general enough" error.
- Core tests use inline fixtures and never hit the network, except `tests/real_data.rs`, which reads a copy of the local data folder and skips if it is absent.
