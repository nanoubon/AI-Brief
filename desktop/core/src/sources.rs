use crate::models::{FeedFormat, NewsCategory, NewsSource};
use url::Url;

fn src(
    id: &str, name: &str, feed: &str, home: &str, format: FeedFormat, category: NewsCategory, brand: &str,
) -> NewsSource {
    NewsSource {
        id: id.into(),
        name: name.into(),
        feed_url: Url::parse(feed).expect("built-in feed URL"),
        homepage_url: Url::parse(home).expect("built-in homepage URL"),
        format,
        category,
        is_enabled: true,
        is_custom: false,
        brand_hex: brand.into(),
    }
}

pub fn default_sources() -> Vec<NewsSource> {
    use FeedFormat::{Atom, Rss};
    use NewsCategory::*;
    vec![
        src("openai-news", "OpenAI News", "https://openai.com/news/rss.xml", "https://openai.com/news", Rss, ModelsAndLabs, "#10A37F"),
        src("google-deepmind", "Google DeepMind", "https://deepmind.google/blog/rss.xml", "https://deepmind.google/blog/", Rss, ModelsAndLabs, "#4285F4"),
        src("google-ai-blog", "Google AI Blog", "https://blog.google/technology/ai/rss/", "https://blog.google/technology/ai/", Rss, ModelsAndLabs, "#6E7BFF"),
        src("huggingface-blog", "Hugging Face Blog", "https://huggingface.co/blog/feed.xml", "https://huggingface.co/blog", Rss, DevOpenSource, "#F59E0B"),
        src("simon-willison", "Simon Willison", "https://simonwillison.net/atom/everything/", "https://simonwillison.net/", Atom, DevOpenSource, "#34D399"),
        src("nvidia-ai", "NVIDIA AI Blog", "https://blogs.nvidia.com/feed/", "https://blogs.nvidia.com/", Rss, Industry, "#76B900"),
        src("techcrunch-ai", "TechCrunch AI", "https://techcrunch.com/category/artificial-intelligence/feed/", "https://techcrunch.com/category/artificial-intelligence/", Rss, Industry, "#0A9E01"),
        src("the-verge-ai", "The Verge AI", "https://www.theverge.com/rss/ai-artificial-intelligence/index.xml", "https://www.theverge.com/ai-artificial-intelligence", Atom, Industry, "#E11D48"),
        src("ars-technica-ai", "Ars Technica AI", "https://feeds.arstechnica.com/arstechnica/technology-lab", "https://arstechnica.com/information-technology/", Rss, Industry, "#F97316"),
        src("mit-tech-review-ai", "MIT Tech Review", "https://www.technologyreview.com/topic/artificial-intelligence/feed", "https://www.technologyreview.com/topic/artificial-intelligence/", Rss, Research, "#A78BFA"),
        src("arxiv-cs-ai", "arXiv cs.AI", "https://export.arxiv.org/rss/cs.AI", "https://arxiv.org/list/cs.AI/recent", Rss, Research, "#C084FC"),
    ]
}
