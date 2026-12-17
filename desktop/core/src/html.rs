use regex::{Captures, Regex};
use std::sync::LazyLock;
use url::Url;

fn re(p: &str) -> Regex {
    Regex::new(p).expect("constant regex")
}

static ENTITY: LazyLock<Regex> =
    LazyLock::new(|| re(r"&(?:#(x[0-9A-Fa-f]+|[0-9]+)|([A-Za-z][A-Za-z0-9]+));"));
// The `regex` crate has no backreferences, so one pattern per tag.
static SCRIPT_BLOCKS: LazyLock<Vec<Regex>> = LazyLock::new(|| {
    ["script", "style", "noscript"]
        .iter()
        .map(|t| re(&format!(r"(?is)<{t}[^>]*>.*?</{t}>")))
        .collect()
});
static BLOCK_BREAK: LazyLock<Regex> =
    LazyLock::new(|| re(r"(?i)</?(p|br|div|li|h[1-6]|blockquote)[^>]*>"));
static ANY_TAG: LazyLock<Regex> = LazyLock::new(|| re(r"<[^>]+>"));
static ARXIV_PREFIX: LazyLock<Regex> =
    LazyLock::new(|| re(r"(?i)^arXiv:\S+\s+Announce Type:\s*\S+\s*(Abstract:\s*)?"));
static IMG_SRC: LazyLock<Regex> =
    LazyLock::new(|| re(r#"(?i)<img[^>]+?\b(?:src|data-src)\s*=\s*["']([^"']+)["']"#));

fn named_entity(name: &str) -> Option<&'static str> {
    Some(match name {
        "amp" => "&",
        "lt" => "<",
        "gt" => ">",
        "quot" => "\"",
        "apos" => "'",
        "nbsp" => " ",
        "rsquo" => "\u{2019}",
        "lsquo" => "\u{2018}",
        "rdquo" => "\u{201D}",
        "ldquo" => "\u{201C}",
        "mdash" => "\u{2014}",
        "ndash" => "\u{2013}",
        "hellip" => "\u{2026}",
        "bull" => "\u{2022}",
        "middot" => "\u{00B7}",
        "copy" => "\u{00A9}",
        "reg" => "\u{00AE}",
        "trade" => "\u{2122}",
        "laquo" => "\u{00AB}",
        "raquo" => "\u{00BB}",
        _ => return None,
    })
}

/// Single-pass decode so `&amp;lt;` becomes `&lt;`, never `<`. Unknown entities stay as written.
pub fn unescape_html(input: &str) -> String {
    if !input.contains('&') {
        return input.to_string();
    }
    ENTITY
        .replace_all(input, |c: &Captures| {
            if let Some(num) = c.get(1) {
                let n = num.as_str();
                let code = match n.strip_prefix(['x', 'X']) {
                    Some(hex) => u32::from_str_radix(hex, 16).ok(),
                    None => n.parse().ok(),
                };
                if let Some(ch) = code.and_then(char::from_u32) {
                    return ch.to_string();
                }
            } else if let Some(rep) = named_entity(&c[2].to_lowercase()) {
                return rep.to_string();
            }
            c[0].to_string()
        })
        .into_owned()
}

pub fn collapse_whitespace(s: &str) -> String {
    s.split_whitespace().collect::<Vec<_>>().join(" ")
}

pub fn strip_html_tags(html: &str) -> String {
    let mut text = html.to_string();
    for r in SCRIPT_BLOCKS.iter() {
        text = r.replace_all(&text, " ").into_owned();
    }
    let text = BLOCK_BREAK.replace_all(&text, " ");
    let text = ANY_TAG.replace_all(&text, "");
    collapse_whitespace(&unescape_html(&text))
}

pub fn clean_arxiv_description(text: &str) -> String {
    ARXIV_PREFIX.replace(text, "").trim().to_string()
}

pub fn is_web_url(url: &Url) -> bool {
    matches!(url.scheme(), "http" | "https")
}

pub fn is_generic_logo_or_bad_image_url(url: &str) -> bool {
    let lower = url.to_lowercase();
    const BLOCKED: [&str; 11] = [
        "arxiv-logo", "logo-fb", "favicon", "apple-icon", "apple-touch-icon", "1x1", "pixel",
        "gravatar", "default-og", "og-default", "site-logo",
    ];
    if BLOCKED.iter().any(|b| lower.contains(b)) {
        return true;
    }
    let path = lower.split(['?', '#']).next().unwrap_or(&lower);
    path.ends_with(".svg") || path.ends_with(".ico")
}

pub fn resolve_url(raw: &str, base: Option<&Url>) -> Option<Url> {
    let unescaped = unescape_html(raw);
    let trimmed = unescaped.trim();
    if trimmed.is_empty() {
        return None;
    }
    if trimmed.starts_with("//") {
        let scheme = base.map_or("https", |b| b.scheme());
        return Url::parse(&format!("{scheme}:{trimmed}")).ok();
    }
    if let Ok(url) = Url::parse(trimmed) {
        return Some(url);
    }
    base.and_then(|b| b.join(trimmed).ok())
}

pub fn extract_first_image_url(html: &str, base: Option<&Url>) -> Option<Url> {
    IMG_SRC.captures_iter(html).find_map(|c| {
        let raw = unescape_html(&c[1]);
        let raw = raw.trim();
        if raw.is_empty() || raw.starts_with("data:") || is_generic_logo_or_bad_image_url(raw) {
            return None;
        }
        resolve_url(raw, base).filter(is_web_url)
    })
}

/// Drops fragment, tracking params and trailing slashes so one story has one id.
pub fn canonical_url(url: &Url) -> Url {
    let mut u = url.clone();
    u.set_fragment(None);
    if let Some(query) = url.query() {
        let kept: Vec<&str> = query
            .split('&')
            .filter(|seg| {
                let name = url::form_urlencoded::parse(seg.as_bytes())
                    .next()
                    .map(|(k, _)| k.to_lowercase())
                    .unwrap_or_default();
                !(matches!(name.as_str(), "ref" | "source" | "rss" | "cmpid")
                    || ["utm_", "fbclid", "gclid", "mc_cid", "mc_eid"]
                        .iter()
                        .any(|p| name.starts_with(p)))
            })
            .collect();
        if kept.is_empty() {
            u.set_query(None);
        } else {
            u.set_query(Some(&kept.join("&")));
        }
    }
    let trimmed = u.path().trim_end_matches('/');
    if u.path().len() > 1 {
        let p = if trimmed.is_empty() { "/" } else { trimmed }.to_string();
        u.set_path(&p);
    }
    u
}

pub fn fnv1a64_hex(s: &str) -> String {
    let mut hash: u64 = 0xcbf29ce484222325;
    for b in s.bytes() {
        hash ^= b as u64;
        hash = hash.wrapping_mul(0x100000001b3);
    }
    format!("{hash:016x}")
}

pub fn stable_article_id(url: &Url) -> String {
    fnv1a64_hex(canonical_url(url).as_str())
}
