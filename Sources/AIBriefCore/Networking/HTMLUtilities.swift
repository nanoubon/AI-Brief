import Foundation

public enum HTMLUtilities {
    // Compiled once; the patterns are constants, so `try!` can only fail on a typo caught by the tests.
    private static let htmlEntityRegex = try! NSRegularExpression(
        pattern: #"&(?:#(x[0-9A-Fa-f]+|[0-9]+)|([A-Za-z][A-Za-z0-9]+));"#
    )
    private static let scriptBlockRegex = try! NSRegularExpression(
        pattern: #"<(script|style|noscript)[^>]*>[\s\S]*?</\1>"#, options: [.caseInsensitive]
    )
    private static let blockBreakRegex = try! NSRegularExpression(
        pattern: #"</?(p|br|div|li|h[1-6]|blockquote)[^>]*>"#, options: [.caseInsensitive]
    )
    private static let anyTagRegex = try! NSRegularExpression(pattern: #"<[^>]+>"#)
    private static let arxivPrefixRegex = try! NSRegularExpression(
        pattern: #"^arXiv:\S+\s+Announce Type:\s*\S+\s*(Abstract:\s*)?"#, options: [.caseInsensitive]
    )
    private static let imgSrcRegex = try! NSRegularExpression(
        pattern: #"<img[^>]+?\b(?:src|data-src)\s*=\s*["']([^"']+)["']"#, options: [.caseInsensitive]
    )

    private static let namedEntities: [String: String] = [
        "amp": "&",
        "lt": "<",
        "gt": ">",
        "quot": "\"",
        "apos": "'",
        "nbsp": " ",
        "rsquo": "\u{2019}",
        "lsquo": "\u{2018}",
        "rdquo": "\u{201D}",
        "ldquo": "\u{201C}",
        "mdash": "\u{2014}",
        "ndash": "\u{2013}",
        "hellip": "\u{2026}",
        "bull": "\u{2022}",
        "middot": "\u{00B7}",
        "copy": "\u{00A9}",
        "reg": "\u{00AE}",
        "trade": "\u{2122}",
        "laquo": "\u{00AB}",
        "raquo": "\u{00BB}"
    ]

    /// Decodes named and numeric HTML entities in a single pass so already-escaped sequences
    /// like `&amp;lt;` or `&amp;#8230;` are never double-decoded.
    public static func unescapeHTML(_ input: String) -> String {
        guard input.contains("&") else { return input }
        let nsString = input as NSString
        let matches = htmlEntityRegex.matches(
            in: input,
            range: NSRange(location: 0, length: nsString.length)
        )
        guard !matches.isEmpty else { return input }

        let mutable = NSMutableString(string: input)
        for match in matches.reversed() {
            let numericRange = match.range(at: 1)
            let namedRange = match.range(at: 2)

            if numericRange.location != NSNotFound {
                let codeString = nsString.substring(with: numericRange)
                let scalarValue: UInt32?
                if codeString.lowercased().hasPrefix("x") {
                    scalarValue = UInt32(codeString.dropFirst(), radix: 16)
                } else {
                    scalarValue = UInt32(codeString, radix: 10)
                }
                if let scalarValue, let scalar = UnicodeScalar(scalarValue) {
                    mutable.replaceCharacters(in: match.range, with: String(scalar))
                }
            } else if namedRange.location != NSNotFound {
                let name = nsString.substring(with: namedRange).lowercased()
                if let replacement = namedEntities[name] {
                    mutable.replaceCharacters(in: match.range, with: replacement)
                }
            }
        }
        return mutable as String
    }

    public static func stripHTMLTags(_ html: String) -> String {
        var text = html
        // Remove script/style blocks completely before stripping tags
        text = scriptBlockRegex.stringByReplacingMatches(
            in: text,
            range: NSRange(location: 0, length: (text as NSString).length),
            withTemplate: " "
        )

        // Replace block breaks with spaces so words don't glue together
        text = blockBreakRegex.stringByReplacingMatches(
            in: text,
            range: NSRange(location: 0, length: (text as NSString).length),
            withTemplate: " "
        )

        text = anyTagRegex.stringByReplacingMatches(
            in: text,
            range: NSRange(location: 0, length: (text as NSString).length),
            withTemplate: ""
        )

        text = unescapeHTML(text)
        return collapseWhitespace(text)
    }

    public static func collapseWhitespace(_ string: String) -> String {
        string
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func cleanArxivDescription(_ text: String) -> String {
        let cleaned = arxivPrefixRegex.stringByReplacingMatches(
            in: text,
            range: NSRange(location: 0, length: (text as NSString).length),
            withTemplate: ""
        )
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    public static func isGenericLogoOrBadImageURL(_ urlString: String) -> Bool {
        let lower = urlString.lowercased()
        let blockedSubstrings = [
            "arxiv-logo", "logo-fb", "favicon", "apple-icon", "apple-touch-icon",
            "1x1", "pixel", "gravatar", "default-og", "og-default", "site-logo"
        ]
        if blockedSubstrings.contains(where: { lower.contains($0) }) {
            return true
        }
        let pathWithoutQuery = lower.split(separator: "?").first.map(String.init) ?? lower
        return pathWithoutQuery.hasSuffix(".svg") || pathWithoutQuery.hasSuffix(".ico")
    }

    public static func extractFirstImageURL(fromHTML html: String, baseURL: URL? = nil) -> URL? {
        let nsHTML = html as NSString
        let matches = imgSrcRegex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        for match in matches {
            let raw = unescapeHTML(nsHTML.substring(with: match.range(at: 1)))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty, !raw.hasPrefix("data:") else { continue }
            if isGenericLogoOrBadImageURL(raw) {
                continue
            }
            if let resolved = resolveURL(raw, relativeTo: baseURL), isWebURL(resolved) {
                return resolved
            }
        }
        return nil
    }

    public static func resolveURL(_ raw: String, relativeTo baseURL: URL?) -> URL? {
        let trimmed = unescapeHTML(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("//") {
            let scheme = baseURL?.scheme ?? "https"
            return URL(string: "\(scheme):\(trimmed)")
        }
        if let url = URL(string: trimmed), url.scheme != nil {
            return url
        }
        if let baseURL, let relative = URL(string: trimmed, relativeTo: baseURL)?.absoluteURL {
            return relative
        }
        return nil
    }

    public static func canonicalURL(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
            return url
        }
        components.fragment = nil
        if let scheme = components.scheme?.lowercased() {
            components.scheme = scheme
        }
        if let host = components.host?.lowercased() {
            components.host = host
        }
        if let queryItems = components.queryItems, !queryItems.isEmpty {
            let blockedPrefixes = ["utm_", "fbclid", "gclid", "mc_cid", "mc_eid"]
            let blockedExact: Set<String> = ["ref", "source", "rss", "cmpid"]
            let filtered = queryItems.filter { item in
                let lower = item.name.lowercased()
                if blockedExact.contains(lower) { return false }
                return !blockedPrefixes.contains { lower.hasPrefix($0) }
            }
            components.queryItems = filtered.isEmpty ? nil : filtered
        }
        var normalized = components.url ?? url
        let path = normalized.path
        if path.count > 1 && path.hasSuffix("/") {
            components.path = String(path.dropLast())
            normalized = components.url ?? normalized
        }
        return normalized
    }

    public static func stableArticleID(for url: URL) -> String {
        let canonical = canonicalURL(url).absoluteString
        return fnv1a64Hex(canonical)
    }

    public static func fnv1a64Hex(_ string: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        let prime: UInt64 = 0x100000001b3
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* prime
        }
        return String(format: "%016llx", hash)
    }
}
