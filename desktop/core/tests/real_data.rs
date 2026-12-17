use aibrief_core::{html::{fnv1a64_hex, stable_article_id}, store::LocalStore};
use std::fs;

/// Compat check against the Swift app's real cache. Skips when no cache exists (CI).
#[test]
fn swift_cache_loads_ids_match_and_roundtrips() {
    let Some(real) = dirs::data_dir().map(|d| d.join("AIBrief/articles_cache.json")).filter(|p| p.exists()) else {
        eprintln!("no Swift cache, skipping");
        return;
    };
    let tmp = tempfile::tempdir().unwrap();
    fs::copy(&real, tmp.path().join("articles_cache.json")).unwrap();
    let store = LocalStore::new(Some(tmp.path().to_path_buf()));

    let articles = store.load_cached_articles();
    assert!(!articles.is_empty(), "cache failed to decode (moved to .corrupt?)");
    // Ids written by a pre-"harden" Swift build hash the raw link (trailing slash kept).
    // Anything else differing from the current algorithm is a real bug.
    let bad: Vec<_> = articles
        .iter()
        .filter(|a| a.id != stable_article_id(&a.link) && a.id != fnv1a64_hex(a.link.as_str()))
        .map(|a| a.link.as_str())
        .collect();
    assert!(bad.is_empty(), "{} of {} ids unexplained, e.g. {:?}", bad.len(), articles.len(), &bad[..bad.len().min(3)]);

    store.save_cached_articles(&articles);
    assert_eq!(store.load_cached_articles(), articles);
}

#[test]
fn swift_read_ids_load() {
    let Some(real) = dirs::data_dir().map(|d| d.join("AIBrief/read_ids.json")).filter(|p| p.exists()) else { return };
    let tmp = tempfile::tempdir().unwrap();
    fs::copy(&real, tmp.path().join("read_ids.json")).unwrap();
    let store = LocalStore::new(Some(tmp.path().to_path_buf()));
    let ids = store.load_read_ids();
    assert!(!ids.is_empty());
    store.save_read_ids(&ids);
    assert_eq!(store.load_read_ids(), ids);
}
