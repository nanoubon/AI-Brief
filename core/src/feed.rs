//! RSS/Atom parser. Event-driven port of the Swift `XMLFeedDelegate`; the Swift tests pin its edge cases
//! (Atom link priority, <published> over <updated>, nested <source>), which is why this is not `feed-rs`.
use std::collections::{BTreeSet, HashMap};

use chrono::{DateTime, NaiveDate, NaiveDateTime, TimeZone, Utc};
use quick_xml::events::{BytesStart, Event};
use quick_xml::{Reader, XmlVersion};
use url::Url;

use crate::html::*;
use crate::models::{FeedFormat, NewsArticle, NewsSource};

#[derive(Debug, thiserror::Error)]
pub enum FeedParseError {
    #[error("Unable to parse XML feed.")]
    InvalidXml,
    #[error("The feed contains no recognizable RSS or Atom entries.")]
    EmptyFeed,
}

pub struct ParsedFeed {
    pub title: String,
    pub format: FeedFormat,
    pub articles: Vec<NewsArticle>,
}

pub fn parse(data: &[u8], source: &NewsSource) -> Result<Vec<NewsArticle>, FeedParseError> {
    parse_with_metadata(data, source).map(|f| f.articles)
}

pub fn parse_with_metadata(data: &[u8], source: &NewsSource) -> Result<ParsedFeed, FeedParseError> {
    let mut reader = Reader::from_reader(data);
    reader.config_mut().check_end_names = false; // real-world feeds are sloppy; keep what parsed
    let mut d = Delegate::new(source);
    let mut buf = Vec::new();
    let ok = loop {
        match reader.read_event_into(&mut buf) {
            Ok(Event::Start(e)) => d.start(&e),
            Ok(Event::Empty(e)) => {
                d.start(&e);
                d.end(&lower(e.name().as_ref()));
            }
            Ok(Event::End(e)) => d.end(&lower(e.name().as_ref())),
            Ok(Event::Text(t)) => d.buffer.push_str(&t),
            Ok(Event::CData(t)) => d.buffer.push_str(&t),
            Ok(Event::GeneralRef(r)) => {
                if let Ok(Some(ch)) = r.resolve_char_ref() {
                    d.buffer.push(ch);
                } else if let Some(s) = quick_xml::escape::resolve_predefined_entity(&r) {
                    d.buffer.push_str(s);
                }
            }
            Ok(Event::Eof) => {
                // Like Swift's XMLParser: empty input or unclosed elements is a parse failure.
                break d.started && d.path.is_empty();
            }
            Ok(_) => {}
            Err(_) => break false,
        }
        buf.clear();
    };
    if !ok && d.articles.is_empty() {
        return Err(FeedParseError::InvalidXml);
    }
    let title = collapse_whitespace(&unescape_html(&d.feed_title));
    Ok(ParsedFeed {
        title: if title.is_empty() { source.name.clone() } else { title },
        format: d.detected_format.unwrap_or(source.format),
        articles: d.articles,
    })
}

fn lower(name: &str) -> String {
    name.to_lowercase()
}

pub fn parse_date(raw: &str) -> Option<DateTime<Utc>> {
    let t = raw.trim();
    if t.is_empty() {
        return None;
    }
    if let Ok(d) = DateTime::parse_from_rfc3339(t).or_else(|_| DateTime::parse_from_rfc2822(t)) {
        return Some(d.with_timezone(&Utc));
    }
    for f in [
        "%a, %d %b %Y %H:%M:%S %z", "%d %b %Y %H:%M:%S %z", "%Y-%m-%dT%H:%M:%S%z",
        "%Y-%m-%dT%H:%M:%S%.f%z", "%Y-%m-%d %H:%M:%S %z",
    ] {
        if let Ok(d) = DateTime::parse_from_str(t, f) {
            return Some(d.with_timezone(&Utc));
        }
    }
    if let Ok(d) = NaiveDateTime::parse_from_str(t, "%a, %d %b %Y %H:%M:%S GMT") {
        return Some(Utc.from_utc_datetime(&d));
    }
    NaiveDate::parse_from_str(t, "%Y-%m-%d").ok().map(|d| Utc.from_utc_datetime(&d.and_hms_opt(0, 0, 0).unwrap()))
}

struct Delegate<'a> {
    source: &'a NewsSource,
    detected_format: Option<FeedFormat>,
    feed_title: String,
    articles: Vec<NewsArticle>,

    path: Vec<String>,
    started: bool,
    in_item: bool,
    is_atom_entry: bool,
    in_author: bool,
    in_nested_source: bool,
    pub_date_from_updated: bool,

    title: String,
    link: String,
    link_priority: u8,
    guid: String,
    description: String,
    content: String,
    pub_date: String,
    author: String,
    categories: Vec<String>,
    image: Option<Url>,
    buffer: String,
}

impl<'a> Delegate<'a> {
    fn new(source: &'a NewsSource) -> Self {
        Delegate {
            source,
            detected_format: None,
            feed_title: String::new(),
            articles: vec![],
            path: vec![],
            started: false,
            in_item: false,
            is_atom_entry: false,
            in_author: false,
            in_nested_source: false,
            pub_date_from_updated: false,
            title: String::new(),
            link: String::new(),
            link_priority: 0,
            guid: String::new(),
            description: String::new(),
            content: String::new(),
            pub_date: String::new(),
            author: String::new(),
            categories: vec![],
            image: None,
            buffer: String::new(),
        }
    }

    fn reset_item(&mut self, atom: bool) {
        self.in_item = true;
        self.is_atom_entry = atom;
        self.in_author = false;
        self.in_nested_source = false;
        self.pub_date_from_updated = false;
        for s in [&mut self.title, &mut self.link, &mut self.guid, &mut self.description, &mut self.content, &mut self.pub_date, &mut self.author] {
            s.clear();
        }
        self.link_priority = 0;
        self.categories.clear();
        self.image = None;
    }

    fn start(&mut self, e: &BytesStart) {
        let name = lower(e.name().as_ref());
        self.path.push(name.clone());
        self.started = true;
        self.buffer.clear();

        match name.as_str() {
            "rss" | "channel" => {
                self.detected_format.get_or_insert(FeedFormat::Rss);
            }
            "feed" => self.detected_format = Some(FeedFormat::Atom),
            "item" => {
                self.reset_item(false);
                self.detected_format = Some(FeedFormat::Rss);
                return;
            }
            "entry" => {
                self.reset_item(true);
                self.detected_format = Some(FeedFormat::Atom);
                return;
            }
            _ => {}
        }
        if !self.in_item {
            return;
        }
        // Atom <source> inside <entry> describes the original feed, not the entry.
        if self.is_atom_entry && name == "source" {
            self.in_nested_source = true;
            return;
        }
        if self.in_nested_source {
            return;
        }

        let attrs: HashMap<String, String> = e
            .attributes()
            .flatten()
            .filter_map(|a| Some((lower(a.key.as_ref()), a.normalized_value(XmlVersion::Implicit1_0).ok()?.into_owned())))
            .collect();
        let attr = |k: &str| attrs.get(k).map(String::as_str).unwrap_or("");

        if name == "author" || name == "dc:creator" {
            self.in_author = true;
        }
        if self.is_atom_entry && name == "link" {
            let rel = if attrs.contains_key("rel") { attr("rel").to_lowercase() } else { "alternate".into() };
            let href = attr("href");
            let ty = attr("type").to_lowercase();
            if !href.is_empty() {
                if rel == "enclosure" && ty.starts_with("image/") && self.image.is_none() {
                    self.image = self.validated_image(href);
                } else if rel == "alternate" {
                    // Prefer text/html alternates over PDF/JSON ones.
                    let priority = if ty.contains("html") { 3 } else if ty.is_empty() { 2 } else { 1 };
                    if priority > self.link_priority {
                        self.link = href.to_string();
                        self.link_priority = priority;
                    }
                }
            }
        }
        if self.is_atom_entry && name == "category" && !attr("term").is_empty() {
            self.categories.push(attr("term").to_string());
        }
        if name == "enclosure" && self.image.is_none() {
            let ty = attr("type").to_lowercase();
            let url = attr("url");
            if !url.is_empty() && (ty.is_empty() || ty.starts_with("image/")) {
                let lowered = url.to_lowercase();
                let path = lowered.split(['?', '#']).next().unwrap_or(&lowered);
                if ty.starts_with("image/") || [".jpg", ".jpeg", ".png", ".webp", ".avif"].iter().any(|x| path.ends_with(x)) {
                    self.image = self.validated_image(url);
                }
            }
        }
        if (name == "media:content" || name == "media:thumbnail") && self.image.is_none() && !attr("url").is_empty() {
            let medium = attr("medium").to_lowercase();
            let ty = attr("type").to_lowercase();
            if medium.is_empty() || medium == "image" || ty.starts_with("image/") || name == "media:thumbnail" {
                self.image = self.validated_image(attr("url"));
            }
        }
    }

    fn end(&mut self, name: &str) {
        let value = self.buffer.trim().to_string();
        self.buffer.clear();

        if !self.in_item {
            if name == "title" && self.path.len() <= 3 && self.feed_title.is_empty() {
                self.feed_title = value;
            }
            self.path.pop();
            return;
        }
        if name == "item" || name == "entry" {
            self.finalize();
            self.in_item = false;
            self.in_author = false;
            self.in_nested_source = false;
            self.path.pop();
            return;
        }
        if self.is_atom_entry && name == "source" {
            self.in_nested_source = false;
            self.path.pop();
            return;
        }
        if self.in_nested_source {
            self.path.pop();
            return;
        }

        match name {
            "title" if self.title.is_empty() => self.title = value,
            "link" if !self.is_atom_entry && self.link.is_empty() && !value.is_empty() => self.link = value,
            "guid" | "id" if self.guid.is_empty() => self.guid = value,
            "description" | "summary" if self.description.is_empty() => self.description = value,
            "content:encoded" | "content" if self.content.is_empty() => self.content = value,
            "pubdate" | "published" | "dc:date" if !value.is_empty() => {
                // A real publish date wins over an <updated> date seen earlier in the entry.
                if self.pub_date.is_empty() || self.pub_date_from_updated {
                    self.pub_date = value;
                    self.pub_date_from_updated = false;
                }
            }
            "updated" if !value.is_empty() && self.pub_date.is_empty() => {
                self.pub_date = value;
                self.pub_date_from_updated = true;
            }
            "name" if self.in_author && self.author.is_empty() => self.author = value,
            "author" | "dc:creator" => {
                if self.author.is_empty() && !value.is_empty() {
                    self.author = value;
                }
                self.in_author = false;
            }
            "category" if !value.is_empty() => self.categories.push(value),
            _ => {}
        }
        self.path.pop();
    }

    fn validated_image(&self, raw: &str) -> Option<Url> {
        resolve_url(raw, Some(&self.source.homepage_url))
            .filter(|u| is_web_url(u) && !is_generic_logo_or_bad_image_url(u.as_str()))
    }

    fn finalize(&mut self) {
        let title = collapse_whitespace(&unescape_html(&self.title));
        if title.is_empty() {
            return;
        }
        let candidate = if self.link.is_empty() { &self.guid } else { &self.link };
        // Only web links: a file:// or app:// link would be opened by "Open original".
        let Some(link) = resolve_url(candidate, Some(&self.source.homepage_url)).filter(is_web_url) else {
            return;
        };

        let html = if self.content.is_empty() { &self.description } else { &self.content };
        if self.image.is_none() && !html.is_empty() {
            self.image = extract_first_image_url(html, Some(&link));
        }
        if self.image.is_none() && !self.content.is_empty() && !self.description.is_empty() {
            self.image = extract_first_image_url(&self.description, Some(&link));
        }

        let mut summary = strip_html_tags(if self.description.is_empty() { &self.content } else { &self.description });
        let host = link.host_str().unwrap_or("").to_lowercase();
        if self.source.id == "arxiv-cs-ai" || host == "arxiv.org" || host.ends_with(".arxiv.org") {
            summary = clean_arxiv_description(&summary);
        }
        if summary.chars().count() > 360 {
            let cut: String = summary.chars().take(357).collect();
            summary = format!("{}\u{2026}", cut.trim());
        }

        let published = parse_date(&self.pub_date).unwrap_or_else(Utc::now);
        let author = collapse_whitespace(&unescape_html(&self.author));
        let tags: Vec<String> = self
            .categories
            .iter()
            .map(|c| collapse_whitespace(&unescape_html(c)))
            .filter(|c| !c.is_empty() && c.chars().count() <= 32)
            .collect::<BTreeSet<_>>()
            .into_iter()
            .take(4)
            .collect();
        let words = strip_html_tags(html).split(' ').filter(|w| !w.is_empty()).count();

        let mut a = NewsArticle::new(title, summary, link, published, self.source);
        a.raw_html_content = (!html.is_empty()).then(|| html.clone());
        a.image_url = self.image.take();
        a.author = (!author.is_empty()).then_some(author);
        a.tags = tags;
        a.estimated_read_minutes = words.max(120).div_ceil(220).max(1) as u32;
        self.articles.push(a);
    }
}
