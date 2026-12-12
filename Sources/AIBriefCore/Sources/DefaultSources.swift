import Foundation

public enum DefaultSources {
    private static func staticURL(_ string: String) -> URL {
        guard let url = URL(string: string) else {
            preconditionFailure("Invalid built-in source URL: \(string)")
        }
        return url
    }

    public static let all: [NewsSource] = [
        NewsSource(
            id: "openai-news",
            name: "OpenAI News",
            feedURL: staticURL("https://openai.com/news/rss.xml"),
            homepageURL: staticURL("https://openai.com/news"),
            format: .rss,
            category: .modelsAndLabs,
            brandHex: "#10A37F"
        ),
        NewsSource(
            id: "google-deepmind",
            name: "Google DeepMind",
            feedURL: staticURL("https://deepmind.google/blog/rss.xml"),
            homepageURL: staticURL("https://deepmind.google/blog/"),
            format: .rss,
            category: .modelsAndLabs,
            brandHex: "#4285F4"
        ),
        NewsSource(
            id: "google-ai-blog",
            name: "Google AI Blog",
            feedURL: staticURL("https://blog.google/technology/ai/rss/"),
            homepageURL: staticURL("https://blog.google/technology/ai/"),
            format: .rss,
            category: .modelsAndLabs,
            brandHex: "#6E7BFF"
        ),
        NewsSource(
            id: "huggingface-blog",
            name: "Hugging Face Blog",
            feedURL: staticURL("https://huggingface.co/blog/feed.xml"),
            homepageURL: staticURL("https://huggingface.co/blog"),
            format: .rss,
            category: .devOpenSource,
            brandHex: "#F59E0B"
        ),
        NewsSource(
            id: "simon-willison",
            name: "Simon Willison",
            feedURL: staticURL("https://simonwillison.net/atom/everything/"),
            homepageURL: staticURL("https://simonwillison.net/"),
            format: .atom,
            category: .devOpenSource,
            brandHex: "#34D399"
        ),
        NewsSource(
            id: "nvidia-ai",
            name: "NVIDIA AI Blog",
            feedURL: staticURL("https://blogs.nvidia.com/feed/"),
            homepageURL: staticURL("https://blogs.nvidia.com/"),
            format: .rss,
            category: .industry,
            brandHex: "#76B900"
        ),
        NewsSource(
            id: "techcrunch-ai",
            name: "TechCrunch AI",
            feedURL: staticURL("https://techcrunch.com/category/artificial-intelligence/feed/"),
            homepageURL: staticURL("https://techcrunch.com/category/artificial-intelligence/"),
            format: .rss,
            category: .industry,
            brandHex: "#0A9E01"
        ),
        NewsSource(
            id: "the-verge-ai",
            name: "The Verge AI",
            feedURL: staticURL("https://www.theverge.com/rss/ai-artificial-intelligence/index.xml"),
            homepageURL: staticURL("https://www.theverge.com/ai-artificial-intelligence"),
            format: .atom,
            category: .industry,
            brandHex: "#E11D48"
        ),
        NewsSource(
            id: "ars-technica-ai",
            name: "Ars Technica AI",
            feedURL: staticURL("https://feeds.arstechnica.com/arstechnica/technology-lab"),
            homepageURL: staticURL("https://arstechnica.com/information-technology/"),
            format: .rss,
            category: .industry,
            brandHex: "#F97316"
        ),
        NewsSource(
            id: "mit-tech-review-ai",
            name: "MIT Tech Review",
            feedURL: staticURL("https://www.technologyreview.com/topic/artificial-intelligence/feed"),
            homepageURL: staticURL("https://www.technologyreview.com/topic/artificial-intelligence/"),
            format: .rss,
            category: .research,
            brandHex: "#A78BFA"
        ),
        NewsSource(
            id: "arxiv-cs-ai",
            name: "arXiv cs.AI",
            feedURL: staticURL("https://export.arxiv.org/rss/cs.AI"),
            homepageURL: staticURL("https://arxiv.org/list/cs.AI/recent"),
            format: .rss,
            category: .research,
            brandHex: "#C084FC"
        )
    ]
}
