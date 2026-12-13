//! Ports of Swift FeedParserTests (same inline fixtures).
use aibrief_core::aggregator::{deduplicate_and_sort, merge};
use aibrief_core::feed::{parse, parse_date};
use aibrief_core::html::stable_article_id;
use aibrief_core::models::{NewsArticle, NewsCategory, NewsSource};
use aibrief_core::sources::default_sources;
use chrono::{Duration, Utc};
use std::collections::HashSet;
use url::Url;

fn source(id: &str) -> NewsSource {
    default_sources().into_iter().find(|s| s.id == id).unwrap()
}
fn u(s: &str) -> Url {
    Url::parse(s).unwrap()
}
fn date(s: &str) -> chrono::DateTime<Utc> {
    parse_date(s).unwrap()
}

#[test]
fn parses_rss2_feed() {
    let xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<rss xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:media="http://search.yahoo.com/mrss/" version="2.0">
  <channel>
    <title>OpenAI News</title>
    <link>https://openai.com/news</link>
    <item>
      <title><![CDATA[How Mazda and OpenAI &amp; Co are building agents]]></title>
      <description><![CDATA[Mazda &amp; OpenAI explore AI agents for automotive design.]]></description>
      <link>https://openai.com/index/mazda-openai?utm_source=rss&amp;utm_medium=feed</link>
      <dc:creator><![CDATA[OpenAI Research]]></dc:creator>
      <category><![CDATA[AI Adoption]]></category>
      <media:content url="https://cdn.openai.com/hero.jpg" medium="image" />
      <pubDate>Wed, 09 Dec 2026 16:04:39 GMT</pubDate>
    </item>
  </channel>
</rss>"#;
    let articles = parse(xml.as_bytes(), &source("openai-news")).unwrap();
    assert_eq!(articles.len(), 1);
    let a = &articles[0];
    assert_eq!(a.title, "How Mazda and OpenAI & Co are building agents");
    assert_eq!(a.summary, "Mazda & OpenAI explore AI agents for automotive design.");
    assert_eq!(a.author.as_deref(), Some("OpenAI Research"));
    assert_eq!(a.image_url.as_ref().map(Url::as_str), Some("https://cdn.openai.com/hero.jpg"));
    assert_eq!(a.tags, ["AI Adoption"]);
    assert_eq!(a.source_id, "openai-news");
    assert_eq!(a.category, NewsCategory::ModelsAndLabs);
    assert_eq!(a.id, stable_article_id(&u("https://openai.com/index/mazda-openai")));
}

#[test]
fn parses_atom_feed() {
    let xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>AI | The Verge</title>
  <entry>
    <author><name>Jay Peters</name></author>
    <title type="html"><![CDATA[Google&#8217;s Gemini Agent Rolls Out]]></title>
    <link rel="alternate" type="text/html" href="https://www.theverge.com/tech/1052532/google-gemini-agent" />
    <published>2026-12-09T09:30:00-05:00</published>
    <summary type="html"><![CDATA[Google is rolling out its Gemini agent [&#8230;]]]></summary>
    <content type="html">
      &lt;img src="https://platform.theverge.com/uploads/gemini.jpg?quality=90&amp;#038;strip=all" /&gt;
      &lt;p&gt;Full story details inside.&lt;/p&gt;
    </content>
    <category term="AI" />
  </entry>
</feed>"#;
    let articles = parse(xml.as_bytes(), &source("the-verge-ai")).unwrap();
    assert_eq!(articles.len(), 1);
    let a = &articles[0];
    assert_eq!(a.title, "Google\u{2019}s Gemini Agent Rolls Out");
    assert_eq!(a.summary, "Google is rolling out its Gemini agent [\u{2026}]");
    assert_eq!(a.author.as_deref(), Some("Jay Peters"));
    assert_eq!(a.image_url.as_ref().map(Url::as_str), Some("https://platform.theverge.com/uploads/gemini.jpg?quality=90&strip=all"));
    assert_eq!(a.tags, ["AI"]);
}

#[test]
fn atom_ignores_nested_source_and_prefers_html_alternate() {
    let xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>Research Feed</title>
  <entry>
    <title>Actual Entry Title</title>
    <link rel="self" type="application/atom+xml" href="https://example.com/feed/entry-1" />
    <link rel="alternate" type="application/pdf" href="https://example.com/paper.pdf" />
    <link rel="alternate" type="text/html" href="https://example.com/paper.html" />
    <published>2026-12-09T10:00:00Z</published>
    <summary>Entry abstract text.</summary>
    <source>
      <title>Nested Origin Feed Title</title>
      <updated>2020-01-01T00:00:00Z</updated>
      <link rel="alternate" type="text/html" href="https://origin.example.com/" />
    </source>
  </entry>
</feed>"#;
    let articles = parse(xml.as_bytes(), &source("the-verge-ai")).unwrap();
    assert_eq!(articles.len(), 1);
    assert_eq!(articles[0].title, "Actual Entry Title");
    assert_eq!(articles[0].link.as_str(), "https://example.com/paper.html");
    assert_eq!(articles[0].published_at, date("2026-12-09T10:00:00Z"));
}

#[test]
fn rss_enclosure_query_params_and_scheme_validation() {
    let xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0">
  <channel>
    <title>AI Blog</title>
    <item>
      <title>Query Param Image</title>
      <link>https://example.com/post-1</link>
      <enclosure url="https://cdn.example.com/cover.webp?w=1200&amp;q=85" />
    </item>
    <item>
      <title>Unsafe Enclosure</title>
      <link>https://example.com/post-2</link>
      <enclosure url="file:///etc/passwd.jpg" type="image/jpeg" />
    </item>
  </channel>
</rss>"#;
    let articles = parse(xml.as_bytes(), &source("openai-news")).unwrap();
    assert_eq!(articles.len(), 2);
    assert_eq!(articles[0].image_url.as_ref().map(Url::as_str), Some("https://cdn.example.com/cover.webp?w=1200&q=85"));
    assert!(articles[1].image_url.is_none());
}

#[test]
fn cleans_arxiv_prefix() {
    let xml = r#"<?xml version='1.0' encoding='UTF-8'?>
<rss version="2.0">
  <channel>
    <title>cs.AI updates</title>
    <item>
      <title>Trustworthy LLMs for Healthcare</title>
      <link>https://arxiv.org/abs/2612.11759</link>
      <description>arXiv:2612.11759v1 Announce Type: new
      Abstract: We benchmark clinical safety across frontier models.</description>
      <pubDate>Wed, 09 Dec 2026 05:15:23 +0000</pubDate>
    </item>
  </channel>
</rss>"#;
    let articles = parse(xml.as_bytes(), &source("arxiv-cs-ai")).unwrap();
    assert_eq!(articles.len(), 1);
    assert_eq!(articles[0].summary, "We benchmark clinical safety across frontier models.");
}

#[test]
fn skips_non_web_links_and_prefers_published_over_updated() {
    let xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>Test</title>
  <entry>
    <title>Local app link</title>
    <link rel="alternate" href="file:///System/Applications/Calculator.app" />
  </entry>
  <entry>
    <title>Edited post</title>
    <link rel="alternate" href="https://example.com/edited" />
    <updated>2026-12-09T12:00:00Z</updated>
    <published>2026-01-01T00:00:00Z</published>
  </entry>
</feed>"#;
    let articles = parse(xml.as_bytes(), &source("the-verge-ai")).unwrap();
    assert_eq!(articles.iter().map(|a| a.title.as_str()).collect::<Vec<_>>(), ["Edited post"]);
    assert_eq!(articles[0].published_at, date("2026-01-01T00:00:00Z"));
}

#[test]
fn empty_published_does_not_overwrite_updated() {
    let xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>Test</title>
  <entry>
    <title>Updated Only Entry</title>
    <link rel="alternate" href="https://example.com/updated-only" />
    <updated>2026-12-09T12:00:00Z</updated>
    <published></published>
  </entry>
</feed>"#;
    let articles = parse(xml.as_bytes(), &source("the-verge-ai")).unwrap();
    assert_eq!(articles.len(), 1);
    assert_eq!(articles[0].published_at, date("2026-12-09T12:00:00Z"));
}

#[test]
fn empty_and_truncated_input_are_errors() {
    let src = source("openai-news");
    assert!(parse(b"", &src).is_err());
    assert!(parse(b"<html><body>not a feed", &src).is_err());
}

#[test]
fn truncated_feed_keeps_complete_items() {
    let xml = "<rss><channel><item><title>A</title><link>https://e.com/a</link></item><item><title>B";
    let articles = parse(xml.as_bytes(), &source("openai-news")).unwrap();
    assert_eq!(articles.len(), 1);
}

fn art(title: &str, summary: &str, link: &str, age_secs: i64, source_id: &str) -> NewsArticle {
    let mut s = source("openai-news");
    s.id = source_id.into();
    NewsArticle::new(title.into(), summary.into(), u(link), Utc::now() - Duration::seconds(age_secs), &s)
}

#[test]
fn dedupes_by_canonical_url_and_keeps_richer_sorted_newest_first() {
    let bare = art("Frontier Release", "Short", "https://example.com/post/?utm_source=a", 3600, "s1");
    let mut rich = art("Frontier Release", "Much richer summary describing everything about the frontier model release in detail.", "https://example.com/post", 3600, "s1");
    rich.image_url = Some(u("https://example.com/cover.png"));
    let newest = art("Brand New Story", "Just published", "https://example.com/newest", 0, "s2");

    let result = deduplicate_and_sort(vec![bare, rich, newest]);
    assert_eq!(result.len(), 2);
    assert_eq!(result[0].title, "Brand New Story");
    assert_eq!(result[1].image_url.as_ref().map(Url::as_str), Some("https://example.com/cover.png"));
}

#[test]
fn title_merge_never_leaves_two_articles_with_same_id() {
    let a = art("Same Title", "s", "https://example.com/a", 0, "s1");
    let mut b = art("Same Title", "s", "https://example.com/b", 0, "s1");
    b.image_url = Some(u("https://example.com/i.png"));
    let c = art("Edited Title", "s", "https://example.com/b", 0, "s1");

    let result = deduplicate_and_sort(vec![a, b, c]);
    let ids: HashSet<_> = result.iter().map(|a| a.id.clone()).collect();
    assert_eq!(ids.len(), result.len());
    assert_eq!(result.len(), 1);
}

#[test]
fn merge_drops_articles_from_sources_that_are_off() {
    let on = art("On", "", "https://example.com/on", 0, "on");
    let off = art("Off", "", "https://example.com/off", 0, "off");
    let keep: HashSet<String> = ["on".to_string()].into();
    let merged = merge(vec![on.clone(), off.clone()], &keep);
    assert_eq!(merged.iter().map(|a| a.source_id.as_str()).collect::<Vec<_>>(), ["on"]);
    assert!(merge(vec![on, off], &HashSet::new()).is_empty());
}

#[test]
fn canonical_url_preserves_encoded_slashes_and_strips_trailing_slashes() {
    use aibrief_core::html::canonical_url;
    assert_eq!(canonical_url(&u("https://example.com/items/a%2Fb///")).as_str(), "https://example.com/items/a%2Fb");
    assert_eq!(canonical_url(&u("https://example.com/")).as_str(), "https://example.com/");
}

#[test]
fn web_url_validation_and_logo_filtering() {
    use aibrief_core::html::*;
    assert!(is_web_url(&u("https://example.com/img.png")) && is_web_url(&u("http://example.com/img.png")));
    assert!(!is_web_url(&u("file:///tmp/a.png")) && !is_web_url(&u("javascript:alert(1)")));
    let base = u("https://example.com/article");
    assert!(extract_first_image_url(r#"<img src="file:///tmp/secret.png" /><img src="javascript:alert(1)" />"#, Some(&base)).is_none());
    for bad in [
        "https://arxiv.org/static/browse/0.3.4/images/arxiv-logo-fb.png", "https://example.com/favicon.ico",
        "https://example.com/site-logo.png?w=200", "https://example.com/diagram.svg?v=2",
        "https://example.com/diagram.svg#layer1", "https://example.com/favicon.ico#v2",
    ] {
        assert!(is_generic_logo_or_bad_image_url(bad), "{bad}");
    }
    assert!(!is_generic_logo_or_bad_image_url("https://images.ctfassets.net/kftzwdyauwt9/hero.png?w=1600"));
}
