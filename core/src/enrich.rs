use std::collections::HashSet;
use std::sync::{Arc, LazyLock, Mutex};
use std::time::Duration;

use futures::stream::{self, StreamExt};
use regex::Regex;
use serde::Serialize;
use url::Url;

use crate::html::*;
use crate::models::NewsArticle;

const MAX_PREFIX_BYTES: usize = 65_536;
const IMAGE_KEYS: [&str; 4] = ["og:image", "og:image:secure_url", "twitter:image", "twitter:image:src"];
const DESC_KEYS: [&str; 3] = ["og:description", "twitter:description", "description"];
const BROWSER_UA: &str = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15";

/// Both attribute orders: `property=… content=…` and `content=… property=…`.
static META_PATTERNS: LazyLock<Vec<(&'static str, [Regex; 2])>> = LazyLock::new(|| {
    IMAGE_KEYS
        .iter()
        .chain(DESC_KEYS.iter())
        .map(|&key| {
            let k = regex::escape(key);
            let a = format!(r#"(?i)<meta[^>]+?(?:property|name)\s*=\s*["']{k}["'][^>]+?content\s*=\s*["']([^"']+)["']"#);
            let b = format!(r#"(?i)<meta[^>]+?content\s*=\s*["']([^"']+)["'][^>]+?(?:property|name)\s*=\s*["']{k}["']"#);
            (key, [Regex::new(&a).expect("meta regex"), Regex::new(&b).expect("meta regex")])
        })
        .collect()
});

fn meta_content(key: &str, html: &str) -> Option<String> {
    let (_, regexes) = META_PATTERNS.iter().find(|(k, _)| *k == key)?;
    regexes.iter().find_map(|r| r.captures(html).map(|c| c[1].to_string()))
}

/// (image, description) from `<head>` meta tags (og:, twitter:, plain description).
pub fn extract_metadata(html: &str, base: &Url) -> (Option<Url>, Option<String>) {
    let lower = html.to_ascii_lowercase(); // ASCII-only lowering keeps byte offsets valid
    let head: &str = match lower.find("</head>") {
        Some(i) => &html[..i + "</head>".len()],
        None => {
            let end = html.char_indices().nth(32_768).map_or(html.len(), |(i, _)| i);
            &html[..end]
        }
    };
    let image = IMAGE_KEYS.iter().find_map(|k| {
        let resolved = resolve_url(&meta_content(k, head)?, Some(base))?;
        (is_web_url(&resolved) && !is_generic_logo_or_bad_image_url(resolved.as_str())).then_some(resolved)
    });
    let description = DESC_KEYS.iter().find_map(|k| {
        let cleaned = collapse_whitespace(&unescape_html(&meta_content(k, head)?));
        (cleaned.chars().count() >= 25).then_some(cleaned)
    });
    (image, description)
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct EnrichedMetadata {
    pub article_id: String,
    pub image_url: Option<Url>,
    pub summary: Option<String>,
}

#[derive(Default)]
struct State {
    completed: HashSet<String>,
    in_flight: HashSet<String>,
    cache: std::collections::HashMap<String, EnrichedMetadata>,
}

/// Frees in-flight ids if the enrich future is dropped (cancelled) mid-batch.
struct Release(Arc<Mutex<State>>, Vec<String>);
impl Drop for Release {
    fn drop(&mut self) {
        let mut s = self.0.lock().unwrap();
        for id in &self.1 {
            s.in_flight.remove(id);
        }
    }
}

pub struct MetadataEnricher {
    client: reqwest::Client,
    state: Arc<Mutex<State>>,
}

impl MetadataEnricher {
    pub fn new(timeout: Duration) -> Self {
        let client = reqwest::Client::builder().user_agent(BROWSER_UA).timeout(timeout).build().expect("http client");
        MetadataEnricher { client, state: Arc::default() }
    }

    /// Fills missing images / short summaries from each page's meta tags, `max_concurrent` at a time.
    pub async fn enrich(&self, articles: &[NewsArticle], max_concurrent: usize) -> Vec<EnrichedMetadata> {
        let mut results = vec![];
        let mut candidates: Vec<NewsArticle> = vec![];
        {
            let mut s = self.state.lock().unwrap();
            for a in articles {
                if a.image_url.is_some() && a.summary.chars().count() >= 40 {
                    continue;
                }
                if let Some(c) = s.cache.get(&a.id) {
                    results.push(c.clone());
                } else if !s.completed.contains(&a.id) && s.in_flight.insert(a.id.clone()) {
                    candidates.push(a.clone());
                }
            }
        }
        let _release = Release(self.state.clone(), candidates.iter().map(|a| a.id.clone()).collect());

        let mut done = stream::iter(candidates).map(|a| async move { self.fetch_metadata(a).await }).buffer_unordered(max_concurrent.max(1));
        while let Some((id, meta, mark_complete)) = done.next().await {
            let mut s = self.state.lock().unwrap();
            s.in_flight.remove(&id);
            if mark_complete {
                s.completed.insert(id.clone());
            }
            if let Some(m) = meta {
                s.cache.insert(id, m.clone());
                results.push(m);
            }
        }
        results
    }

    /// Returns (id, metadata, mark_complete). Network errors stay retryable.
    async fn fetch_metadata(&self, a: NewsArticle) -> (String, Option<EnrichedMetadata>, bool) {
        let id = a.id.clone();
        if !is_web_url(&a.link) {
            return (id, None, true);
        }
        let req = self
            .client
            .get(a.link.clone())
            .header(reqwest::header::RANGE, format!("bytes=0-{}", MAX_PREFIX_BYTES - 1))
            .header(reqwest::header::ACCEPT, "text/html,application/xhtml+xml");
        let Ok(mut resp) = req.send().await else { return (id, None, false) };
        let code = resp.status().as_u16();
        if !resp.status().is_success() {
            // Permanent client errors are not retried; 408, 429 and 5xx are transient.
            return (id, None, (400..500).contains(&code) && code != 408 && code != 429);
        }

        let mut buf: Vec<u8> = Vec::with_capacity(16_384);
        loop {
            match resp.chunk().await {
                Ok(Some(chunk)) => {
                    // Stop at </head> in case the server ignored Range and sends the whole page.
                    buf.extend_from_slice(&chunk);
                    let head_closed = buf.windows(7).rev().take(chunk.len() + 6).any(|w| w.eq_ignore_ascii_case(b"</head>"));
                    if buf.len() >= MAX_PREFIX_BYTES || head_closed {
                        break;
                    }
                }
                Ok(None) => break,
                Err(_) => return (id, None, false),
            }
        }
        // Lossy: the byte cut can split a multi-byte character; only that one is replaced.
        let (image, description) = extract_metadata(&String::from_utf8_lossy(&buf), &a.link);
        if image.is_none() && description.is_none() {
            return (id, None, true);
        }
        let short = a.summary.chars().count() < 40;
        let meta = EnrichedMetadata {
            article_id: id.clone(),
            image_url: a.image_url.clone().or(image),
            summary: if short { description } else { None },
        };
        (id, Some(meta), true)
    }
}
