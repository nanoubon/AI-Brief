//! Ports of the Swift LocalStore tests.
use aibrief_core::models::{FeedFormat, NewsArticle, NewsCategory, NewsSource};
use aibrief_core::sources::default_sources;
use aibrief_core::store::{BookmarkSnapshot, LocalStore};
use chrono::{TimeZone, Utc};
use std::collections::HashSet;
use url::Url;

fn custom(id: &str, name: &str, host: &str) -> NewsSource {
    NewsSource {
        id: id.into(),
        name: name.into(),
        feed_url: Url::parse(&format!("https://{host}/rss.xml")).unwrap(),
        homepage_url: Url::parse(&format!("https://{host}")).unwrap(),
        format: FeedFormat::Rss,
        category: NewsCategory::Research,
        is_enabled: true,
        is_custom: true,
        brand_hex: "#7484FF".into(),
    }
}

#[test]
fn persists_articles_bookmarks_read_ids_and_custom_sources() {
    let tmp = tempfile::tempdir().unwrap();
    let store = LocalStore::new(Some(tmp.path().to_path_buf()));
    let src = default_sources().remove(0);
    let article = NewsArticle::new("Test Story".into(), "Summary text".into(), Url::parse("https://example.com/story-1").unwrap(), Utc.timestamp_opt(1_796_800_000, 0).unwrap(), &src);

    store.save_cached_articles(&[article.clone()]);
    let loaded = store.load_cached_articles();
    assert_eq!(loaded.len(), 1);
    assert_eq!(loaded[0].id, article.id);

    let snap = BookmarkSnapshot { bookmarked_ids: [article.id.clone()].into(), saved_articles: [(article.id.clone(), article.clone())].into() };
    store.save_bookmarks(&snap);
    let b = store.load_bookmarks();
    assert!(b.bookmarked_ids.contains(&article.id));
    assert_eq!(b.saved_articles[&article.id].title, "Test Story");

    let ids: HashSet<String> = [article.id.clone()].into();
    store.save_read_ids(&ids);
    assert_eq!(store.load_read_ids(), ids);

    let mut all = default_sources();
    all.push(custom("custom-1", "Custom AI", "custom.ai"));
    store.save_sources(&all);
    let loaded = store.load_sources();
    assert!(loaded.iter().any(|s| s.id == "custom-1" && s.is_custom));
    assert_eq!(loaded.len(), default_sources().len() + 1);
}

#[test]
fn duplicate_source_ids_load_once() {
    let tmp = tempfile::tempdir().unwrap();
    let store = LocalStore::new(Some(tmp.path().to_path_buf()));
    let mut all = default_sources();
    all.push(default_sources().remove(0));
    all.push(custom("custom-dup", "Custom First", "first.example.ai"));
    all.push(custom("custom-dup", "Custom Duplicate", "second.example.ai"));
    store.save_sources(&all);

    let loaded = store.load_sources();
    let ids: HashSet<_> = loaded.iter().map(|s| &s.id).collect();
    assert_eq!(ids.len(), loaded.len());
    assert_eq!(loaded.iter().filter(|s| s.id == "custom-dup").count(), 1);
}

#[test]
fn disabled_flag_on_builtin_source_is_kept() {
    let tmp = tempfile::tempdir().unwrap();
    let store = LocalStore::new(Some(tmp.path().to_path_buf()));
    let mut all = default_sources();
    all[0].is_enabled = false;
    store.save_sources(&all);
    assert!(!store.load_sources()[0].is_enabled);
}

#[test]
fn unreadable_file_is_moved_aside_not_overwritten() {
    let tmp = tempfile::tempdir().unwrap();
    std::fs::write(tmp.path().join("bookmarks.json"), br#"{"old": "format"}"#).unwrap();
    let store = LocalStore::new(Some(tmp.path().to_path_buf()));
    assert!(store.load_bookmarks().bookmarked_ids.is_empty());
    store.save_bookmarks(&BookmarkSnapshot::default());
    let backup = std::fs::read_to_string(tmp.path().join("bookmarks.json.corrupt")).unwrap();
    assert!(backup.contains("old"));
}
