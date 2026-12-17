// Mirrors desktop/app/src-tauri/src/lib.rs (Tauri-independent parts); keep the two in step.
use std::collections::{BTreeMap, HashSet};
use std::sync::{Arc, Mutex};

use aibrief_core::aggregator::{merge, sanitize_article_images, FeedAggregator, FeedSyncEvent};
use aibrief_core::enrich::MetadataEnricher;
use aibrief_core::html::{canonical_url, fnv1a64_hex};
use aibrief_core::models::{NewsArticle, NewsCategory, NewsSource, ReaderDocument};
use aibrief_core::reader::ReaderContentExtractor;
use aibrief_core::store::{BookmarkSnapshot, LocalStore};
use serde::Serialize;
use tokio::runtime::Handle;
use tokio::task::JoinHandle;
use url::Url;

use crate::SyncListener;

pub const MAX_STORED_READ_IDS: usize = 2_000;
const COLD_START_COMMIT_AT: usize = 8;

#[derive(Default)]
pub struct Data {
    pub articles: Vec<NewsArticle>,
    pub sources: Vec<NewsSource>,
    pub bookmarks: BookmarkSnapshot,
    pub read_ids: HashSet<String>,
    pub bootstrapped: bool,
}

pub struct App {
    pub store: LocalStore,
    pub agg: FeedAggregator,
    pub enricher: MetadataEnricher,
    pub reader: ReaderContentExtractor,
    pub data: Mutex<Data>, // never held across an await
    pub refresh: Mutex<Option<JoinHandle<()>>>,
    /// Replaces Tauri's `AppHandle::emit`.
    pub listener: Mutex<Option<Arc<dyn SyncListener>>>,
    pub rt: Handle,
}

#[derive(Serialize, Clone)]
#[serde(rename_all = "camelCase")]
pub struct Snapshot {
    articles: Vec<NewsArticle>,
    sources: Vec<NewsSource>,
    bookmarks: BookmarkSnapshot,
    read_ids: Vec<String>,
}

#[derive(Serialize, Clone, Default)]
#[serde(rename_all = "camelCase")]
pub struct SyncStatus {
    syncing: bool,
    total: usize,
    completed: usize,
    active_source_name: String,
    errors: BTreeMap<String, String>,
    /// Set once on completion (unix seconds).
    finished_at: Option<i64>,
    /// New stories vs. the list shown before this refresh; None on first load.
    new_stories: Option<usize>,
}

impl App {
    pub fn snapshot(&self) -> Snapshot {
        let d = self.data.lock().unwrap();
        Snapshot {
            articles: d.articles.clone(),
            sources: d.sources.clone(),
            bookmarks: d.bookmarks.clone(),
            read_ids: d.read_ids.iter().cloned().collect(),
        }
    }

    fn set_articles(&self, articles: Vec<NewsArticle>) {
        self.data.lock().unwrap().articles = articles.clone();
        self.emit_articles(&articles);
    }

    fn emit_articles(&self, articles: &[NewsArticle]) {
        let l = self.listener.lock().unwrap().clone();
        if let Some(l) = l {
            l.on_articles(serde_json::to_string(articles).unwrap_or_default());
        }
    }

    fn emit_sync(&self, status: &SyncStatus) {
        let l = self.listener.lock().unwrap().clone();
        if let Some(l) = l {
            l.on_sync(serde_json::to_string(status).unwrap_or_default());
        }
    }
}

pub fn start_refresh(st: &Arc<App>) {
    let mut slot = st.refresh.lock().unwrap();
    if let Some(prev) = slot.take() {
        prev.abort(); // a newer refresh supersedes the running one
    }
    let owned = st.clone();
    *slot = Some(st.rt.spawn(async move { run_refresh(owned).await }));
}

async fn run_refresh(st: Arc<App>) {
    let (active, enabled, previous) = {
        let d = st.data.lock().unwrap();
        let active: Vec<NewsSource> = d.sources.iter().filter(|s| s.is_enabled).cloned().collect();
        let enabled: HashSet<String> = active.iter().map(|s| s.id.clone()).collect();
        (active, enabled, d.articles.clone())
    };
    // Drop articles of sources that were turned off or removed; the refresh merges onto what remains.
    let kept = merge(previous.clone(), &enabled);
    if kept.len() != previous.len() {
        st.set_articles(kept.clone());
    }
    let previous_ids: HashSet<String> = kept.iter().map(|a| a.id.clone()).collect();
    let mut status = SyncStatus { syncing: true, total: active.len(), ..Default::default() };
    if active.is_empty() {
        status.syncing = false;
        st.emit_sync(&status);
        return;
    }
    st.emit_sync(&status);

    let mut staged = kept;
    let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel();
    let fetch = st.agg.stream_articles(&active, tx);
    let consume = async {
        while let Some(ev) = rx.recv().await {
            match ev {
                FeedSyncEvent::SourceStarted { source_name, .. } if status.active_source_name.is_empty() => status.active_source_name = source_name,
                FeedSyncEvent::SourceCompleted { source_name, articles, .. } => {
                    status.completed += 1;
                    status.active_source_name = source_name;
                    staged.extend(articles);
                    // Cold start only: commit early so the first paint isn't an empty screen.
                    let empty = st.data.lock().unwrap().articles.is_empty();
                    if empty && staged.len() >= COLD_START_COMMIT_AT {
                        st.set_articles(sanitize_article_images(merge(staged.clone(), &enabled)));
                    }
                }
                FeedSyncEvent::SourceFailed { source_id, source_name, message } => {
                    status.completed += 1;
                    status.active_source_name = source_name;
                    status.errors.insert(source_id, message);
                }
                FeedSyncEvent::Finished => break,
                _ => {}
            }
            st.emit_sync(&status);
        }
    };
    tokio::join!(fetch, consume);

    let merged = sanitize_article_images(merge(staged, &enabled));
    let added = merged.iter().filter(|a| !previous_ids.contains(&a.id)).count();
    st.set_articles(merged.clone());
    status.syncing = false;
    status.finished_at = Some(chrono::Utc::now().timestamp());
    status.new_stories = (!previous_ids.is_empty() && added > 0).then_some(added);
    st.emit_sync(&status);
    st.store.save_cached_articles(&merged);

    enrich_visible(&st).await;
}

async fn enrich_visible(st: &Arc<App>) {
    let targets: Vec<NewsArticle> = st.data.lock().unwrap().articles.iter().take(24).cloned().collect();
    let enriched = st.enricher.enrich(&targets, 4).await;
    if enriched.is_empty() {
        return;
    }
    let mut articles = st.data.lock().unwrap().articles.clone();
    let mut changed = false;
    for a in &mut articles {
        if let Some(info) = enriched.iter().find(|e| e.article_id == a.id) {
            if a.image_url.is_none() && info.image_url.is_some() {
                a.image_url = info.image_url.clone();
                changed = true;
            }
            if a.summary.chars().count() < 40 && info.summary.is_some() {
                a.summary = info.summary.clone().unwrap();
                changed = true;
            }
        }
    }
    if changed {
        st.store.save_cached_articles(&articles);
        st.set_articles(articles);
    }
}

pub fn bootstrap(st: &Arc<App>) -> Snapshot {
    if !std::mem::replace(&mut st.data.lock().unwrap().bootstrapped, true) {
        let (cached, bookmarks, read_ids, sources) =
            (st.store.load_cached_articles(), st.store.load_bookmarks(), st.store.load_read_ids(), st.store.load_sources());
        let enabled: HashSet<String> = sources.iter().filter(|s| s.is_enabled).map(|s| s.id.clone()).collect();
        let mut d = st.data.lock().unwrap();
        d.articles = merge(sanitize_article_images(cached), &enabled);
        d.sources = sources;
        d.bookmarks = bookmarks;
        d.read_ids = read_ids;
        drop(d);
        start_refresh(st);
    }
    st.snapshot()
}

pub async fn load_document(st: Arc<App>, article_id: String) -> Result<ReaderDocument, String> {
    let article = {
        let d = st.data.lock().unwrap();
        d.articles.iter().find(|a| a.id == article_id).or_else(|| d.bookmarks.saved_articles.get(&article_id)).cloned()
    };
    let article = article.ok_or("Unknown article")?;
    Ok(st.reader.load_document(&article).await)
}

/// Marks ids read/unread; returns the stored set (bounded, like Swift's persistReadIDs).
pub fn set_read(st: &App, ids: Vec<String>, is_read: bool) -> Vec<String> {
    let mut d = st.data.lock().unwrap();
    for id in ids {
        if is_read { d.read_ids.insert(id); } else { d.read_ids.remove(&id); }
    }
    if d.read_ids.len() > MAX_STORED_READ_IDS {
        // Keep ids of visible/bookmarked articles first, then fill the rest of the budget.
        let active: HashSet<&String> = d.articles.iter().map(|a| &a.id).chain(d.bookmarks.bookmarked_ids.iter()).collect();
        let (mut bounded, rest): (Vec<String>, Vec<String>) = d.read_ids.iter().cloned().partition(|id| active.contains(id));
        bounded.extend(rest.into_iter().take(MAX_STORED_READ_IDS.saturating_sub(bounded.len())));
        d.read_ids = bounded.into_iter().collect();
    }
    st.store.save_read_ids(&d.read_ids);
    d.read_ids.iter().cloned().collect()
}

pub fn toggle_bookmark(st: &App, article_id: String) -> Result<BookmarkSnapshot, String> {
    let mut d = st.data.lock().unwrap();
    if d.bookmarks.bookmarked_ids.remove(&article_id) {
        d.bookmarks.saved_articles.remove(&article_id);
    } else {
        let a = d.articles.iter().find(|a| a.id == article_id).cloned().ok_or("Unknown article")?;
        d.bookmarks.bookmarked_ids.insert(article_id.clone());
        d.bookmarks.saved_articles.insert(article_id, a);
    }
    st.store.save_bookmarks(&d.bookmarks);
    Ok(d.bookmarks.clone())
}

pub fn set_source_enabled(st: &Arc<App>, source_id: String, enabled: bool) -> Vec<NewsSource> {
    let sources = {
        let mut d = st.data.lock().unwrap();
        match d.sources.iter_mut().find(|s| s.id == source_id) {
            Some(s) if s.is_enabled != enabled => s.is_enabled = enabled,
            _ => return d.sources.clone(),
        }
        st.store.save_sources(&d.sources);
        d.sources.clone()
    };
    start_refresh(st);
    sources
}

pub async fn add_custom_source(st: Arc<App>, url: String, category: NewsCategory) -> Result<Vec<NewsSource>, String> {
    let url = Url::parse(url.trim()).ok().filter(|u| matches!(u.scheme(), "http" | "https"))
        .ok_or("Please enter a valid http:// or https:// RSS/Atom URL.")?;
    let wanted = canonical_url(&url);
    if st.data.lock().unwrap().sources.iter().any(|s| canonical_url(&s.feed_url) == wanted) {
        return Err("This RSS feed is already in your sources list.".into());
    }
    let (title, format, _) = st.agg.validate_custom_feed(&url).await.map_err(|e| e.to_string())?;
    let host = url.host_str().unwrap_or("Custom Feed");
    let category = if matches!(category, NewsCategory::All | NewsCategory::Saved) { NewsCategory::Industry } else { category };
    let source = NewsSource {
        id: format!("custom-{}", fnv1a64_hex(url.as_str())),
        name: title,
        feed_url: url.clone(),
        homepage_url: Url::parse(&format!("{}://{host}", url.scheme())).unwrap_or_else(|_| url.clone()),
        format,
        category,
        is_enabled: true,
        is_custom: true,
        brand_hex: category.accent_hex().into(),
    };
    let sources = {
        let mut d = st.data.lock().unwrap();
        d.sources.push(source);
        st.store.save_sources(&d.sources);
        d.sources.clone()
    };
    start_refresh(&st);
    Ok(sources)
}

pub fn remove_custom_source(st: &Arc<App>, source_id: String) -> Vec<NewsSource> {
    let sources = {
        let mut d = st.data.lock().unwrap();
        d.sources.retain(|s| !(s.id == source_id && s.is_custom));
        st.store.save_sources(&d.sources);
        d.sources.clone()
    };
    start_refresh(st);
    sources
}
