use std::collections::{HashMap, HashSet};
use std::time::Duration;

use futures::stream::{FuturesUnordered, StreamExt};
use serde::Serialize;
use tokio::sync::mpsc::UnboundedSender;
use url::Url;

use crate::feed::{self, FeedParseError};
use crate::html::fnv1a64_hex;
use crate::models::{FeedFormat, NewsArticle, NewsCategory, NewsSource};

#[derive(Debug, thiserror::Error)]
pub enum FetchError {
    #[error("HTTP {0} returned by feed server.")]
    HttpStatus(u16),
    #[error("{0}")]
    Network(#[from] reqwest::Error),
    #[error(transparent)]
    Parse(#[from] FeedParseError),
}

#[derive(Debug, Clone, Serialize)]
#[serde(tag = "type", rename_all = "camelCase")]
pub enum FeedSyncEvent {
    #[serde(rename_all = "camelCase")]
    SourceStarted { source_id: String, source_name: String },
    #[serde(rename_all = "camelCase")]
    SourceCompleted { source_id: String, source_name: String, articles: Vec<NewsArticle> },
    #[serde(rename_all = "camelCase")]
    SourceFailed { source_id: String, source_name: String, message: String },
    Finished,
}

#[derive(Clone)]
pub struct FeedAggregator {
    client: reqwest::Client,
}

impl FeedAggregator {
    pub fn new(timeout: Duration) -> Self {
        let mut headers = reqwest::header::HeaderMap::new();
        headers.insert(
            reqwest::header::ACCEPT,
            "application/rss+xml, application/atom+xml, application/xml, text/xml, */*".parse().unwrap(),
        );
        let client = reqwest::Client::builder()
            .user_agent("AIBrief/1.0 (RSS Reader)")
            .default_headers(headers)
            .timeout(timeout)
            .build()
            .expect("http client");
        FeedAggregator { client }
    }

    /// Fetches every enabled source concurrently, sending events as each finishes.
    /// Drop the future to cancel. A closed receiver just stops the sends.
    pub async fn stream_articles(&self, sources: &[NewsSource], tx: UnboundedSender<FeedSyncEvent>) {
        let mut pending = FuturesUnordered::new();
        for s in sources.iter().filter(|s| s.is_enabled).cloned() {
            let _ = tx.send(FeedSyncEvent::SourceStarted { source_id: s.id.clone(), source_name: s.name.clone() });
            pending.push(async move {
                let result = self.fetch_feed(&s).await;
                (s, result)
            });
        }
        while let Some((s, result)) = pending.next().await {
            let (source_id, source_name) = (s.id.clone(), s.name.clone());
            let _ = tx.send(match result {
                Ok(articles) => FeedSyncEvent::SourceCompleted { source_id, source_name, articles },
                Err(e) => FeedSyncEvent::SourceFailed { source_id, source_name, message: e.to_string() },
            });
        }
        let _ = tx.send(FeedSyncEvent::Finished);
    }

    pub async fn fetch_feed(&self, source: &NewsSource) -> Result<Vec<NewsArticle>, FetchError> {
        let data = self.fetch_bytes(&source.feed_url).await?;
        Ok(feed::parse(&data, source)?)
    }

    /// Returns (title, format, sample count); errors when the feed has no entries.
    pub async fn validate_custom_feed(&self, url: &Url) -> Result<(String, FeedFormat, usize), FetchError> {
        let host = url.host_str().unwrap_or("");
        let probe = NewsSource {
            id: format!("probe-{}", fnv1a64_hex(url.as_str())),
            name: if host.is_empty() { "Custom RSS".into() } else { host.into() },
            feed_url: url.clone(),
            homepage_url: Url::parse(&format!("{}://{host}", url.scheme())).unwrap_or_else(|_| url.clone()),
            format: FeedFormat::Rss,
            category: NewsCategory::Industry,
            is_enabled: true,
            is_custom: true,
            brand_hex: "#7484FF".into(),
        };
        let parsed = feed::parse_with_metadata(&self.fetch_bytes(url).await?, &probe)?;
        if parsed.articles.is_empty() {
            return Err(FeedParseError::EmptyFeed.into());
        }
        Ok((parsed.title, parsed.format, parsed.articles.len()))
    }

    async fn fetch_bytes(&self, url: &Url) -> Result<Vec<u8>, FetchError> {
        let resp = self.client.get(url.clone()).send().await?;
        let status = resp.status();
        if !status.is_success() {
            return Err(FetchError::HttpStatus(status.as_u16()));
        }
        Ok(resp.bytes().await?.to_vec())
    }
}

fn richness(a: &NewsArticle) -> usize {
    (if a.image_url.is_some() { 100 } else { 0 }) + a.summary.chars().count().min(300) + (if a.author.is_some() { 10 } else { 0 })
}

/// Dedupes by id, then by normalized title (richer entry wins), newest first.
pub fn deduplicate_and_sort(articles: Vec<NewsArticle>) -> Vec<NewsArticle> {
    let mut by_id: HashMap<String, NewsArticle> = HashMap::new();
    let mut by_title: HashMap<String, String> = HashMap::new();

    for article in articles {
        let norm: String = article.title.to_lowercase().chars().filter(|c| c.is_alphanumeric()).collect();
        let existing_id = if by_id.contains_key(&article.id) { Some(article.id.clone()) } else { by_title.get(&norm).cloned() };
        match existing_id.filter(|id| by_id.contains_key(id)) {
            Some(existing_id) => {
                if richness(&article) > richness(&by_id[&existing_id]) {
                    // Store the winner under its own id so two entries can never share one.
                    by_id.remove(&existing_id);
                    for id in by_title.values_mut().filter(|id| **id == existing_id) {
                        *id = article.id.clone();
                    }
                    if !norm.is_empty() {
                        by_title.insert(norm, article.id.clone());
                    }
                    by_id.insert(article.id.clone(), article);
                }
            }
            None => {
                if !norm.is_empty() {
                    by_title.insert(norm, article.id.clone());
                }
                by_id.insert(article.id.clone(), article);
            }
        }
    }

    let mut out: Vec<NewsArticle> = by_id.into_values().collect();
    out.sort_by(|a, b| b.published_at.cmp(&a.published_at).then_with(|| a.title.cmp(&b.title)));
    out
}

/// Drops articles from sources that are off or removed, then dedupes and sorts.
pub fn merge(articles: Vec<NewsArticle>, keeping_source_ids: &HashSet<String>) -> Vec<NewsArticle> {
    deduplicate_and_sort(articles.into_iter().filter(|a| keeping_source_ids.contains(&a.source_id)).collect())
}

/// Drops image URLs that are generic logos/favicons so cards fall back to generated art.
pub fn sanitize_article_images(articles: Vec<NewsArticle>) -> Vec<NewsArticle> {
    articles
        .into_iter()
        .map(|mut a| {
            if a.image_url.as_ref().is_some_and(|u| crate::html::is_generic_logo_or_bad_image_url(u.as_str())) {
                a.image_url = None;
            }
            a
        })
        .collect()
}
