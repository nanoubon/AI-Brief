import Foundation
import OSLog

public struct BookmarkSnapshot: Codable, Sendable {
    public var bookmarkedIDs: Set<String>
    public var savedArticles: [String: NewsArticle]

    public init(bookmarkedIDs: Set<String> = [], savedArticles: [String: NewsArticle] = [:]) {
        self.bookmarkedIDs = bookmarkedIDs
        self.savedArticles = savedArticles
    }
}

public actor LocalStore {
    private static let logger = Logger(subsystem: "com.aibrief.core", category: "LocalStore")

    private let baseDirectory: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(baseDirectory: URL? = nil) {
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            let newDir = appSupport.appendingPathComponent("AIBrief", isDirectory: true)
            let legacyDir = appSupport.appendingPathComponent("AnimaNews", isDirectory: true)
            let fm = FileManager.default
            if !fm.fileExists(atPath: newDir.path), fm.fileExists(atPath: legacyDir.path) {
                try? fm.copyItem(at: legacyDir, to: newDir)
            }
            self.baseDirectory = newDir
        }

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted]
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    private func ensureDirectoryExists() throws {
        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
    }

    private func fileURL(_ name: String) -> URL {
        baseDirectory.appendingPathComponent(name)
    }

    public func loadCachedArticles() -> [NewsArticle] {
        read([NewsArticle].self, from: "articles_cache.json") ?? []
    }

    public func saveCachedArticles(_ articles: [NewsArticle]) {
        let trimmed = Array(articles.prefix(400))
        write(trimmed, to: "articles_cache.json")
    }

    public func loadBookmarks() -> BookmarkSnapshot {
        read(BookmarkSnapshot.self, from: "bookmarks.json") ?? BookmarkSnapshot()
    }

    public func saveBookmarks(_ snapshot: BookmarkSnapshot) {
        write(snapshot, to: "bookmarks.json")
    }

    public func loadReadIDs() -> Set<String> {
        read(Set<String>.self, from: "read_ids.json") ?? []
    }

    public func saveReadIDs(_ ids: Set<String>) {
        write(ids, to: "read_ids.json")
    }

    public func loadSources() -> [NewsSource] {
        guard let stored = read([NewsSource].self, from: "sources.json"), !stored.isEmpty else {
            return DefaultSources.all
        }
        let storedByID = Dictionary(stored.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var merged: [NewsSource] = DefaultSources.all.map { def in
            if let saved = storedByID[def.id] {
                var updated = def
                updated.isEnabled = saved.isEnabled
                return updated
            }
            return def
        }
        let defaultIDs = Set(DefaultSources.all.map(\.id))
        var seenCustomIDs: Set<String> = []
        let customSources = stored.filter { source in
            (source.isCustom || !defaultIDs.contains(source.id)) && seenCustomIDs.insert(source.id).inserted
        }
        merged.append(contentsOf: customSources)
        return merged
    }

    public func saveSources(_ sources: [NewsSource]) {
        write(sources, to: "sources.json")
    }

    private func read<T: Decodable>(_ type: T.Type, from filename: String) -> T? {
        let url = fileURL(filename)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            Self.logger.error("Failed reading \(filename, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            Self.logger.error("Corrupt or incompatible \(filename, privacy: .public); backing up: \(error.localizedDescription, privacy: .public)")
            // Unreadable (e.g. older format): move it aside so the next save can't overwrite the user's data.
            let backup = url.appendingPathExtension("corrupt")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.moveItem(at: url, to: backup)
            return nil
        }
    }

    private func write<T: Encodable>(_ value: T, to filename: String) {
        do {
            try ensureDirectoryExists()
            let data = try encoder.encode(value)
            try data.write(to: fileURL(filename), options: [.atomic])
        } catch {
            Self.logger.error("Failed writing \(filename, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }
}
