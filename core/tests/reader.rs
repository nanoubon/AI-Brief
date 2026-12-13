//! Ports of the Swift reader + metadata tests.
use aibrief_core::enrich::extract_metadata;
use aibrief_core::models::ReaderBlock;
use aibrief_core::reader::extract;
use url::Url;

fn u(s: &str) -> Url {
    Url::parse(s).unwrap()
}

#[test]
fn extracts_article_blocks_and_strips_noise() {
    let html = r#"<!doctype html>
<html>
  <head>
    <title>Deep Dive Into Reasoning Models</title>
    <meta property="og:image" content="/images/hero.png" />
    <script>console.log("ignore me");</script>
  </head>
  <body>
    <nav><a href="/">Home</a><a href="/about">About</a></nav>
    <article>
      <h1>Deep Dive Into Reasoning Models</h1>
      <p>Modern reasoning architectures allocate adaptive test-time compute to verify intermediate steps before emitting a final response.</p>
      <h2>Key Architectural Gains</h2>
      <p>Across mathematics, formal verification, and multi-file software engineering benchmarks, structured search improves accuracy significantly.</p>
      <blockquote>Verification turns raw generation into dependable engineering.</blockquote>
      <pre><code>let steps = plan(query: prompt)</code></pre>
      <ul>
        <li>Lower hallucination rate on multi-hop tasks</li>
        <li>Predictable latency budgets for interactive tools</li>
      </ul>
      <figure>
        <img src="/images/chart.png" />
        <figcaption>Benchmark latency scaling</figcaption>
      </figure>
    </article>
    <footer><p>Accept cookies to continue reading.</p></footer>
  </body>
</html>"#;
    let doc = extract(html, &u("https://example.org/blog/reasoning"), None);
    assert!(doc.extraction_succeeded);
    assert_eq!(doc.title, "Deep Dive Into Reasoning Models");
    assert_eq!(doc.hero_image_url.as_ref().map(Url::as_str), Some("https://example.org/images/hero.png"));
    assert!(doc.blocks.len() >= 6, "{} blocks", doc.blocks.len());
    assert!(doc.word_count > 35);
    // block kinds and ids come out in document order
    assert!(matches!(&doc.blocks[0], ReaderBlock::Heading { id, level: 1, .. } if id == "b-0"));
    assert!(doc.blocks.iter().any(|b| matches!(b, ReaderBlock::Code { text, .. } if text == "let steps = plan(query: prompt)")));
    assert!(doc.blocks.iter().any(|b| matches!(b, ReaderBlock::Image { caption: Some(c), .. } if c == "Benchmark latency scaling")));
    assert!(!doc.blocks.iter().any(|b| matches!(b, ReaderBlock::Paragraph { text, .. } if text.contains("cookies"))));
}

#[test]
fn nested_article_h4_and_short_paragraphs_survive() {
    let html = r#"<html>
  <head><title>Nested Article Test</title></head>
  <body>
    <article>
      <p>Opening paragraph explaining the full experimental setup and why test-time compute matters.</p>
      <article class="related-card">
        <p>Related card snippet inside the main article body.</p>
      </article>
      <h4>Detailed Findings</h4>
      <p>It works well.</p>
      <p>Final conclusion paragraph that must remain intact even after a nested article card closes earlier in the markup.</p>
    </article>
  </body>
</html>"#;
    let doc = extract(html, &u("https://example.org/blog/nested"), None);
    assert!(doc.extraction_succeeded);
    let texts: Vec<&str> = doc
        .blocks
        .iter()
        .filter_map(|b| match b {
            ReaderBlock::Heading { text, .. } | ReaderBlock::Paragraph { text, .. } => Some(text.as_str()),
            _ => None,
        })
        .collect();
    assert!(texts.contains(&"Detailed Findings"));
    assert!(texts.contains(&"It works well."));
    assert!(texts.iter().any(|t| t.contains("Final conclusion paragraph")));
}

#[test]
fn short_js_shell_pages_are_flagged_for_web_fallback() {
    let html = r#"<html><head><title>Loading...</title></head><body><div id="root">Please enable JavaScript.</div></body></html>"#;
    assert!(!extract(html, &u("https://example.org/spa"), None).extraction_succeeded);
}

#[test]
fn metadata_handles_reversed_attribute_order_relative_urls_and_bad_schemes() {
    let html = r#"<html><head>
    <meta content="/assets/cover-og.webp" property="og:image" />
    <meta content="An inside look at next-generation open weight models and inference." name="description" />
  </head><body></body></html>"#;
    let base = u("https://labs.example.ai/posts/v2");
    let (image, desc) = extract_metadata(html, &base);
    assert_eq!(image.as_ref().map(Url::as_str), Some("https://labs.example.ai/assets/cover-og.webp"));
    assert_eq!(desc.as_deref(), Some("An inside look at next-generation open weight models and inference."));

    let bad = r#"<html><head><meta property="og:image" content="file:///etc/hosts" /></head></html>"#;
    assert!(extract_metadata(bad, &base).0.is_none());
}
