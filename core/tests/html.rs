use aibrief_core::html::*;
use url::Url;

// Vectors produced by running the real Swift HTMLUtilities.stableArticleID.
#[test]
fn ids_match_swift() {
    for (url, canon, id) in [
        ("https://simonwillison.net/2026/Dec/12/sign-in-with-bluesky/", "https://simonwillison.net/2026/Dec/12/sign-in-with-bluesky", "d635310f1dacb5e1"),
        ("https://example.com/a/b?utm_source=x&id=2#frag", "https://example.com/a/b?id=2", "a4ecf9cd24a16f19"),
        ("https://example.com/a//", "https://example.com/a", "046a4934057f51cf"),
    ] {
        let u = Url::parse(url).unwrap();
        assert_eq!(canonical_url(&u).as_str(), canon);
        assert_eq!(stable_article_id(&u), id);
    }
}

#[test]
fn unescape_never_double_decodes() {
    assert_eq!(unescape_html("&amp;lt; &#8230; &#x2014; &bogus;"), "&lt; \u{2026} \u{2014} &bogus;");
}

#[test]
fn strips_tags_scripts_and_glue() {
    assert_eq!(strip_html_tags("<p>Hello</p><p>wor&amp;ld</p><script>x()</script><style>a{}</style>"), "Hello wor&ld");
}

#[test]
fn arxiv_prefix_removed() {
    assert_eq!(clean_arxiv_description("arXiv:2601.1 Announce Type: new Abstract: We show"), "We show");
}

#[test]
fn resolves_relative_and_protocol_relative() {
    let base = Url::parse("https://a.com/x/y").unwrap();
    assert_eq!(resolve_url("/img.png", Some(&base)).unwrap().as_str(), "https://a.com/img.png");
    assert_eq!(resolve_url("//cdn.a.com/i.png", Some(&base)).unwrap().as_str(), "https://cdn.a.com/i.png");
    assert!(resolve_url("rel.png", None).is_none());
}

#[test]
fn first_image_skips_logos_and_data_uris() {
    let html = r#"<img src="data:x"><img src="/favicon.png"><img data-src='/real.jpg'>"#;
    let base = Url::parse("https://a.com/").unwrap();
    assert_eq!(extract_first_image_url(html, Some(&base)).unwrap().as_str(), "https://a.com/real.jpg");
}
