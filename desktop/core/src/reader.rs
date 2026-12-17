//! Article HTML -> `ReaderDocument`. DOM walk replaces the Swift regex scanner (Rust's `regex` has no
//! backreferences); tag handling, thresholds and block ids follow the Swift original.
use std::collections::{HashMap, HashSet, VecDeque};
use std::sync::{LazyLock, Mutex};
use std::time::Duration;

use regex::Regex;
use scraper::{ElementRef, Html};
use url::Url;

use crate::enrich::extract_metadata;
use crate::html::*;
use crate::models::{NewsArticle, ReaderBlock, ReaderDocument};

const MAX_HTML_BYTES: usize = 2 * 1024 * 1024;
const MAX_CACHED_DOCUMENTS: usize = 50;
const NOISE_TAGS: [&str; 12] = ["script", "style", "noscript", "svg", "nav", "header", "footer", "aside", "form", "button", "dialog", "iframe"];
const BROWSER_UA: &str = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15";

static INLINE_TAG: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"<[^>]+>").unwrap());
static NOISE_BLOCKS: LazyLock<Vec<Regex>> = LazyLock::new(|| {
    NOISE_TAGS.iter().map(|t| Regex::new(&format!(r"(?is)<{t}\b[^>]*>.*?</{t}>")).unwrap()).collect()
});
static COMMENTS: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"(?s)<!--.*?-->").unwrap());

/// Removes noise elements and comments as text, before parsing, so their content can't leak into
/// the `inner_html()` of a list item or paragraph (same order as the Swift original).
fn remove_noise(html: &str) -> String {
    let mut out = html.to_string();
    for r in NOISE_BLOCKS.iter() {
        out = r.replace_all(&out, " ").into_owned();
    }
    COMMENTS.replace_all(&out, "").into_owned()
}

fn words(s: &str) -> usize {
    s.split(' ').filter(|w| !w.is_empty()).count()
}

fn is_boilerplate_noise(text: &str) -> bool {
    const PHRASES: [&str; 7] = [
        "accept cookies", "cookie policy", "privacy policy", "subscribe now",
        "sign up for our newsletter", "all rights reserved", "advertisement",
    ];
    let lower = text.to_lowercase();
    PHRASES.iter().any(|p| lower.contains(p)) && text.chars().count() < 140
}

pub fn fallback_document(article: &NewsArticle) -> ReaderDocument {
    let text = if article.summary.is_empty() {
        "This article's full prose could not be extracted into Reader Mode. Use Open original to read the page in your browser.".to_string()
    } else {
        article.summary.clone()
    };
    ReaderDocument {
        url: article.link.clone(),
        title: article.title.clone(),
        byline: article.author.clone(),
        hero_image_url: article.image_url.clone(),
        word_count: words(&text),
        blocks: vec![ReaderBlock::Paragraph { id: "fallback-0".into(), text }],
        estimated_read_minutes: article.estimated_read_minutes.max(1),
        extraction_succeeded: false,
    }
}

fn extract_title(doc: &Html) -> Option<String> {
    let og = doc.root_element().descendants().filter_map(ElementRef::wrap).find_map(|e| {
        let v = e.value();
        (v.name() == "meta" && v.attr("property").is_some_and(|p| p.eq_ignore_ascii_case("og:title"))).then(|| v.attr("content"))?
    });
    let candidates = [og.map(str::to_string), first_text(doc, "h1"), first_text(doc, "title")];
    candidates.into_iter().flatten().map(|raw| strip_html_tags(&raw)).find(|c| c.chars().count() >= 4)
}

fn first_text(doc: &Html, tag: &str) -> Option<String> {
    doc.root_element().descendants().filter_map(ElementRef::wrap).find(|e| e.value().name() == tag).map(|e| e.inner_html())
}

/// Largest outermost `<article>` (then `<main>`) whose inner HTML exceeds 200 bytes.
fn primary_container(doc: &Html) -> Option<ElementRef<'_>> {
    ["article", "main"].iter().find_map(|tag| {
        doc.root_element()
            .descendants()
            .filter_map(ElementRef::wrap)
            .filter(|e| e.value().name() == *tag && !e.ancestors().filter_map(ElementRef::wrap).any(|a| a.value().name() == *tag))
            .map(|e| (e.inner_html().len(), e))
            .filter(|(len, _)| *len > 200)
            .max_by_key(|(len, _)| *len)
            .map(|(_, e)| e)
    })
}

struct Walker<'a> {
    base: &'a Url,
    hero: Option<&'a Url>,
    blocks: Vec<ReaderBlock>,
    seen: HashSet<String>,
}

impl Walker<'_> {
    fn id(&self) -> String {
        format!("b-{}", self.blocks.len())
    }

    fn image_block(&mut self, html: &str, caption: Option<String>) {
        if let Some(url) = extract_first_image_url(html, Some(self.base)).filter(|u| Some(u) != self.hero) {
            self.blocks.push(ReaderBlock::Image { id: self.id(), url, caption });
        }
    }

    fn walk(&mut self, el: ElementRef) {
        let name = el.value().name();
        match name {
            "h1" | "h2" | "h3" | "h4" | "h5" | "h6" => {
                let text = strip_html_tags(&el.inner_html());
                if text.chars().count() >= 3 && !is_boilerplate_noise(&text) && self.seen.insert(text.clone()) {
                    let level = name[1..].parse::<u8>().unwrap_or(2).clamp(1, 3);
                    self.blocks.push(ReaderBlock::Heading { id: self.id(), level, text });
                }
            }
            "p" => {
                let inner = el.inner_html();
                let text = strip_html_tags(&inner);
                if text.chars().count() >= 6 && !is_boilerplate_noise(&text) && self.seen.insert(text.clone()) {
                    self.blocks.push(ReaderBlock::Paragraph { id: self.id(), text });
                } else {
                    self.image_block(&inner, None);
                }
            }
            "blockquote" => {
                let text = strip_html_tags(&el.inner_html());
                if text.chars().count() >= 12 && self.seen.insert(text.clone()) {
                    self.blocks.push(ReaderBlock::Quote { id: self.id(), text });
                }
            }
            "pre" => {
                let code = unescape_html(&INLINE_TAG.replace_all(&el.inner_html(), "")).trim().to_string();
                if !code.is_empty() {
                    self.blocks.push(ReaderBlock::Code { id: self.id(), text: code });
                }
            }
            "ul" | "ol" => {
                let items: Vec<String> = el
                    .children()
                    .filter_map(ElementRef::wrap)
                    .filter(|c| c.value().name() == "li")
                    .map(|li| strip_html_tags(&li.inner_html()))
                    .filter(|t| t.chars().count() >= 4 && !is_boilerplate_noise(t))
                    .collect();
                if !items.is_empty() {
                    self.blocks.push(ReaderBlock::BulletList { id: self.id(), items });
                }
            }
            "figure" => {
                let inner = el.inner_html();
                let caption = el
                    .descendants()
                    .filter_map(ElementRef::wrap)
                    .find(|c| c.value().name() == "figcaption")
                    .map(|c| strip_html_tags(&c.inner_html()))
                    .filter(|c| !c.is_empty());
                self.image_block(&inner, caption);
            }
            "img" => self.image_block(&el.html(), None),
            _ => {
                for child in el.children() {
                    if let Some(c) = ElementRef::wrap(child) {
                        self.walk(c);
                    }
                }
            }
        }
    }
}

pub fn extract(html: &str, url: &Url, fallback: Option<&NewsArticle>) -> ReaderDocument {
    let (meta_image, _) = extract_metadata(html, url);
    let title = extract_title(&Html::parse_document(html)) // title/h1 come from the original page, like Swift
        .or_else(|| fallback.map(|a| a.title.clone()))
        .or_else(|| url.host_str().map(str::to_string))
        .unwrap_or_else(|| "Article".into());
    let hero = fallback.and_then(|a| a.image_url.clone()).or(meta_image);

    let doc = Html::parse_document(&remove_noise(html));
    let mut w = Walker { base: url, hero: hero.as_ref(), blocks: vec![], seen: HashSet::new() };
    w.walk(primary_container(&doc).unwrap_or_else(|| doc.root_element()));
    let blocks = w.blocks;

    let prose_words: usize = blocks
        .iter()
        .map(|b| match b {
            ReaderBlock::Heading { text, .. } | ReaderBlock::Paragraph { text, .. } | ReaderBlock::Quote { text, .. } | ReaderBlock::Code { text, .. } => words(text),
            ReaderBlock::BulletList { items, .. } => items.iter().map(|i| words(i)).sum(),
            ReaderBlock::Image { .. } => 0,
        })
        .sum();
    let prose_chars: usize = blocks
        .iter()
        .map(|b| match b {
            ReaderBlock::Paragraph { text, .. } | ReaderBlock::Quote { text, .. } => text.chars().count(),
            ReaderBlock::BulletList { items, .. } => items.iter().map(|i| i.chars().count()).sum(),
            _ => 0,
        })
        .sum();

    ReaderDocument {
        url: url.clone(),
        title,
        byline: fallback.and_then(|a| a.author.clone()),
        hero_image_url: hero,
        extraction_succeeded: prose_chars >= 180 && blocks.len() >= 2,
        estimated_read_minutes: prose_words.max(80).div_ceil(220).max(1) as u32,
        word_count: prose_words,
        blocks,
    }
}

/// Downloads and extracts articles, keeping the last 50 successful documents.
pub struct ReaderContentExtractor {
    client: reqwest::Client,
    cache: Mutex<(HashMap<String, ReaderDocument>, VecDeque<String>)>,
}

impl ReaderContentExtractor {
    pub fn new(timeout: Duration) -> Self {
        let client = reqwest::Client::builder().user_agent(BROWSER_UA).timeout(timeout).build().expect("http client");
        ReaderContentExtractor { client, cache: Mutex::default() }
    }

    fn store(&self, id: &str, doc: &ReaderDocument) {
        let mut c = self.cache.lock().unwrap();
        if c.0.insert(id.to_string(), doc.clone()).is_none() {
            c.1.push_back(id.to_string());
        }
        while c.1.len() > MAX_CACHED_DOCUMENTS {
            if let Some(old) = c.1.pop_front() {
                c.0.remove(&old);
            }
        }
    }

    pub async fn load_document(&self, article: &NewsArticle) -> ReaderDocument {
        if let Some(doc) = self.cache.lock().unwrap().0.get(&article.id) {
            return doc.clone();
        }
        if is_web_url(&article.link) {
            if let Some(html) = self.download(&article.link).await {
                let doc = extract(&html, &article.link, Some(article));
                if doc.extraction_succeeded {
                    self.store(&article.id, &doc);
                    return doc;
                }
            }
        }
        if let Some(raw) = article.raw_html_content.as_deref().filter(|r| !r.is_empty()) {
            let doc = extract(&format!("<article>{raw}</article>"), &article.link, Some(article));
            if doc.extraction_succeeded {
                self.store(&article.id, &doc);
                return doc;
            }
        }
        // Not cached: the next open retries the download (it may have failed only because we were offline).
        fallback_document(article)
    }

    async fn download(&self, url: &Url) -> Option<String> {
        let mut resp = self.client.get(url.clone()).header(reqwest::header::ACCEPT, "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8").send().await.ok()?;
        if !resp.status().is_success() {
            return None;
        }
        let mime = resp.headers().get(reqwest::header::CONTENT_TYPE).and_then(|v| v.to_str().ok()).map(str::to_lowercase).unwrap_or_default();
        if !(mime.is_empty() || mime.contains("html") || mime.contains("xml") || mime.starts_with("text/")) {
            return None;
        }
        let mut data = Vec::with_capacity(65_536);
        while let Some(chunk) = resp.chunk().await.ok()? {
            data.extend_from_slice(&chunk);
            if data.len() >= MAX_HTML_BYTES {
                break;
            }
        }
        (!data.is_empty()).then(|| String::from_utf8_lossy(&data).into_owned())
    }
}
