use chrono::{DateTime, SecondsFormat, Utc};
use serde::{Deserialize, Serialize};
use url::Url;

use crate::html;

/// Swift's `.iso8601` strategy cannot read fractional seconds, so write whole seconds.
mod iso_secs {
    use super::*;
    use serde::{Deserializer, Serializer};

    pub fn serialize<S: Serializer>(d: &DateTime<Utc>, s: S) -> Result<S::Ok, S::Error> {
        s.serialize_str(&d.to_rfc3339_opts(SecondsFormat::Secs, true))
    }
    pub fn deserialize<'de, D: Deserializer<'de>>(d: D) -> Result<DateTime<Utc>, D::Error> {
        let raw = String::deserialize(d)?;
        DateTime::parse_from_rfc3339(&raw)
            .map(|d| d.with_timezone(&Utc))
            .map_err(serde::de::Error::custom)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum NewsCategory {
    All,
    ModelsAndLabs,
    Research,
    Industry,
    DevOpenSource,
    Saved,
}

impl NewsCategory {
    pub const FEED: [NewsCategory; 4] = [
        NewsCategory::ModelsAndLabs,
        NewsCategory::Research,
        NewsCategory::Industry,
        NewsCategory::DevOpenSource,
    ];

    pub fn display_name(self) -> &'static str {
        match self {
            Self::All => "All Stories",
            Self::ModelsAndLabs => "Models & Labs",
            Self::Research => "Research",
            Self::Industry => "Industry",
            Self::DevOpenSource => "Dev & Open Source",
            Self::Saved => "Saved",
        }
    }

    pub fn short_name(self) -> &'static str {
        match self {
            Self::All => "All",
            Self::ModelsAndLabs => "Models",
            Self::Research => "Research",
            Self::Industry => "Industry",
            Self::DevOpenSource => "Dev & OSS",
            Self::Saved => "Saved",
        }
    }

    pub fn accent_hex(self) -> &'static str {
        match self {
            Self::All | Self::ModelsAndLabs => "#7484FF",
            Self::Research => "#A78BFA",
            Self::Industry => "#38BDF8",
            Self::DevOpenSource => "#34D399",
            Self::Saved => "#FBBF24",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum FeedFormat {
    Rss,
    Atom,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NewsSource {
    pub id: String,
    pub name: String,
    #[serde(rename = "feedURL")]
    pub feed_url: Url,
    #[serde(rename = "homepageURL")]
    pub homepage_url: Url,
    pub format: FeedFormat,
    pub category: NewsCategory,
    pub is_enabled: bool,
    pub is_custom: bool,
    pub brand_hex: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NewsArticle {
    pub id: String,
    pub title: String,
    pub summary: String,
    #[serde(rename = "rawHTMLContent", default, skip_serializing_if = "Option::is_none")]
    pub raw_html_content: Option<String>,
    pub link: Url,
    #[serde(rename = "imageURL", default, skip_serializing_if = "Option::is_none")]
    pub image_url: Option<Url>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub author: Option<String>,
    #[serde(with = "iso_secs")]
    pub published_at: DateTime<Utc>,
    #[serde(rename = "sourceID")]
    pub source_id: String,
    pub source_name: String,
    pub category: NewsCategory,
    pub tags: Vec<String>,
    pub estimated_read_minutes: u32,
}

impl NewsArticle {
    /// Mirrors the Swift initializer: id derives from the link, read time from word count.
    pub fn new(
        title: String,
        summary: String,
        link: Url,
        published_at: DateTime<Utc>,
        source: &NewsSource,
    ) -> Self {
        let words = title.split(' ').filter(|w| !w.is_empty()).count()
            + summary.split(' ').filter(|w| !w.is_empty()).count();
        NewsArticle {
            id: html::stable_article_id(&link),
            title,
            summary,
            raw_html_content: None,
            link,
            image_url: None,
            author: None,
            published_at,
            source_id: source.id.clone(),
            source_name: source.name.clone(),
            category: source.category,
            tags: vec![],
            estimated_read_minutes: words.max(40).div_ceil(180).max(1) as u32,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "camelCase")]
pub enum ReaderBlock {
    Heading { id: String, level: u8, text: String },
    Paragraph { id: String, text: String },
    Quote { id: String, text: String },
    Code { id: String, text: String },
    BulletList { id: String, items: Vec<String> },
    Image { id: String, url: Url, caption: Option<String> },
}

impl ReaderBlock {
    pub fn is_translatable(&self) -> bool {
        match self {
            Self::Code { .. } => false,
            Self::Image { caption, .. } => caption.as_deref().is_some_and(|c| !c.is_empty()),
            _ => true,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReaderDocument {
    pub url: Url,
    pub title: String,
    pub byline: Option<String>,
    pub hero_image_url: Option<Url>,
    pub blocks: Vec<ReaderBlock>,
    pub word_count: usize,
    pub estimated_read_minutes: u32,
    pub extraction_succeeded: bool,
}
