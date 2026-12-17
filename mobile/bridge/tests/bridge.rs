//! Host tests: temp data dir, inline fixtures. Every built-in source is stored disabled and feeds point
//! at 127.0.0.1, so refreshes never reach the internet.
use std::io::{Read, Write};
use std::net::TcpListener;
use std::path::Path;
use std::sync::Arc;

use aibrief_bridge::{Bridge, BridgeError, MAX_STORED_READ_IDS};
use aibrief_core::sources::default_sources;
use serde_json::{json, Value};

/// Port 1 refuses at once: a local, instant fetch failure.
const DEAD_FEED: &str = "http://127.0.0.1:1/feed";

fn seed(dir: &Path) {
    let mut sources: Vec<Value> = default_sources()
        .into_iter()
        .map(|mut s| {
            s.is_enabled = false;
            serde_json::to_value(s).unwrap()
        })
        .collect();
    sources.push(json!({
        "id": "custom-local", "name": "Local", "feedURL": DEAD_FEED, "homepageURL": "http://127.0.0.1:1",
        "format": "rss", "category": "research", "isEnabled": true, "isCustom": true, "brandHex": "#A78BFA"
    }));
    std::fs::write(dir.join("sources.json"), serde_json::to_vec(&sources).unwrap()).unwrap();
    let articles = json!([{
        "id": "a1", "title": "Hello", "summary": "A summary long enough to skip enrichment entirely ok.",
        "link": "http://127.0.0.1:1/a1", "publishedAt": "2026-12-01T10:00:00Z", "sourceID": "custom-local",
        "sourceName": "Local", "category": "research", "tags": [], "estimatedReadMinutes": 1
    }]);
    std::fs::write(dir.join("articles_cache.json"), articles.to_string()).unwrap();
}

fn rt() -> tokio::runtime::Runtime {
    tokio::runtime::Builder::new_current_thread().enable_all().build().unwrap()
}

fn open(dir: &Path) -> Arc<Bridge> {
    let b = Bridge::new(dir.to_str().unwrap().into()).unwrap();
    rt().block_on(b.bootstrap()).unwrap();
    b
}

fn msg(e: BridgeError) -> String {
    e.to_string()
}

fn sources(json: &str) -> Vec<Value> {
    serde_json::from_str(json).unwrap()
}

#[test]
fn bootstrap_returns_snapshot_json() {
    let dir = tempfile::tempdir().unwrap();
    seed(dir.path());
    let b = Bridge::new(dir.path().to_str().unwrap().into()).unwrap();
    let snap: Value = serde_json::from_str(&rt().block_on(b.bootstrap()).unwrap()).unwrap();
    assert_eq!(snap["articles"][0]["id"], "a1");
    assert!(snap["readIds"].is_array());
    assert!(snap["bookmarks"]["bookmarkedIDs"].is_array());
}

#[test]
fn read_ids_are_capped_keeping_visible_articles() {
    let dir = tempfile::tempdir().unwrap();
    seed(dir.path());
    let b = open(dir.path());
    let mut ids: Vec<String> = (0..=MAX_STORED_READ_IDS).map(|i| format!("x{i:05}")).collect();
    ids.push("a1".into());
    let stored: Vec<String> = serde_json::from_str(&b.set_read(ids, true).unwrap()).unwrap();
    assert_eq!(stored.len(), MAX_STORED_READ_IDS);
    assert!(stored.contains(&"a1".to_string()), "visible article id must survive the cap");

    let after: Vec<String> = serde_json::from_str(&b.set_read(vec!["a1".into()], false).unwrap()).unwrap();
    assert!(!after.contains(&"a1".to_string()));
    let on_disk: Vec<String> = serde_json::from_slice(&std::fs::read(dir.path().join("read_ids.json")).unwrap()).unwrap();
    assert_eq!(on_disk.len(), MAX_STORED_READ_IDS - 1);
}

#[test]
fn toggle_bookmark_adds_removes_and_persists() {
    let dir = tempfile::tempdir().unwrap();
    seed(dir.path());
    let b = open(dir.path());
    let snap: Value = serde_json::from_str(&b.toggle_bookmark("a1".into()).unwrap()).unwrap();
    assert_eq!(snap["bookmarkedIDs"], json!(["a1"]));
    assert_eq!(snap["savedArticles"]["a1"]["title"], "Hello");
    assert_eq!(msg(b.toggle_bookmark("nope".into()).unwrap_err()), "Unknown article");
    drop(b);

    let b = Bridge::new(dir.path().to_str().unwrap().into()).unwrap();
    let snap: Value = serde_json::from_str(&rt().block_on(b.bootstrap()).unwrap()).unwrap();
    assert_eq!(snap["bookmarks"]["bookmarkedIDs"], json!(["a1"]));
    let snap: Value = serde_json::from_str(&b.toggle_bookmark("a1".into()).unwrap()).unwrap();
    assert_eq!(snap["bookmarkedIDs"], json!([]));
    assert_eq!(snap["savedArticles"], json!({}));
}

#[test]
fn add_custom_source_rejects_invalid_and_duplicate_urls() {
    let dir = tempfile::tempdir().unwrap();
    seed(dir.path());
    let b = open(dir.path());
    let r = rt();
    for bad in ["not a url", "ftp://example.com/feed", ""] {
        let e = r.block_on(b.add_custom_source(bad.into(), "industry".into())).unwrap_err();
        assert_eq!(msg(e), "Please enter a valid http:// or https:// RSS/Atom URL.");
    }
    // Same feed after canonicalisation: trailing slash, tracking params and fragment are ignored.
    let dup = format!("  {DEAD_FEED}/?utm_source=x#top ");
    let e = r.block_on(b.add_custom_source(dup, "industry".into())).unwrap_err();
    assert_eq!(msg(e), "This RSS feed is already in your sources list.");
    assert!(r.block_on(b.add_custom_source("https://x.test/feed".into(), "bogus".into())).is_err());
}

/// Serves `body` to every connection on a local port; returns the feed URL.
fn serve_feed(body: &'static str) -> String {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let port = listener.local_addr().unwrap().port();
    std::thread::spawn(move || {
        for mut conn in listener.incoming().flatten() {
            let mut buf = [0u8; 4096];
            let _ = conn.read(&mut buf);
            let _ = write!(conn, "HTTP/1.1 200 OK\r\nContent-Type: application/rss+xml\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}", body.len());
        }
    });
    format!("http://127.0.0.1:{port}/rss.xml")
}

const RSS: &str = r#"<?xml version="1.0"?><rss version="2.0"><channel><title>Local Feed</title>
<item><title>Item one</title><link>http://127.0.0.1:1/one</link><description>Body</description>
<pubDate>Wed, 09 Dec 2026 16:04:39 GMT</pubDate></item></channel></rss>"#;

#[test]
fn add_custom_source_builds_id_and_maps_category() {
    let dir = tempfile::tempdir().unwrap();
    seed(dir.path());
    let b = open(dir.path());
    let r = rt();
    let url = serve_feed(RSS);
    let list = sources(&r.block_on(b.add_custom_source(url.clone(), "saved".into())).unwrap());
    let added = list.last().unwrap();
    assert_eq!(added["id"], format!("custom-{}", aibrief_core::html::fnv1a64_hex(&url)));
    assert_eq!(added["name"], "Local Feed");
    assert_eq!(added["category"], "industry");
    assert_eq!(added["brandHex"], "#38BDF8");
    assert_eq!(added["isCustom"], true);
    assert_eq!(added["isEnabled"], true);

    let url2 = serve_feed(RSS);
    let list = sources(&r.block_on(b.add_custom_source(url2, "all".into())).unwrap());
    assert_eq!(list.last().unwrap()["category"], "industry");
    let list = sources(&r.block_on(b.add_custom_source(serve_feed(RSS), "research".into())).unwrap());
    assert_eq!(list.last().unwrap()["category"], "research");
}

#[test]
fn remove_custom_source_only_removes_custom() {
    let dir = tempfile::tempdir().unwrap();
    seed(dir.path());
    let b = open(dir.path());
    let builtin = default_sources()[0].id.clone();
    let before = sources(&b.remove_custom_source("nope".into()).unwrap()).len();
    let list = sources(&b.remove_custom_source(builtin.clone()).unwrap());
    assert_eq!(list.len(), before, "built-ins are never removed");
    let list = sources(&b.remove_custom_source("custom-local".into()).unwrap());
    assert_eq!(list.len(), before - 1);
    assert!(list.iter().all(|s| s["id"] != "custom-local"));
    drop(b);
    let b = open(dir.path());
    let snap: Value = serde_json::from_str(&rt().block_on(b.bootstrap()).unwrap()).unwrap();
    assert!(snap["sources"].as_array().unwrap().iter().all(|s| s["id"] != "custom-local"));
}

#[test]
fn set_source_enabled_persists() {
    let dir = tempfile::tempdir().unwrap();
    seed(dir.path());
    let b = open(dir.path());
    let list = sources(&b.set_source_enabled("custom-local".into(), false).unwrap());
    assert_eq!(list.iter().find(|s| s["id"] == "custom-local").unwrap()["isEnabled"], false);
    drop(b);
    let b = open(dir.path());
    let snap: Value = serde_json::from_str(&rt().block_on(b.bootstrap()).unwrap()).unwrap();
    let s = snap["sources"].as_array().unwrap().iter().find(|s| s["id"] == "custom-local").unwrap().clone();
    assert_eq!(s["isEnabled"], false);
    // Its articles are dropped from the visible list, like desktop's merge on bootstrap.
    assert!(snap["articles"].as_array().unwrap().is_empty());
}
