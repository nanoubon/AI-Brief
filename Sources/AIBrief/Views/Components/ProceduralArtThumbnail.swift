import SwiftUI
import AppKit
import ImageIO
import AIBriefCore

actor ImageMemoryCache {
    static let shared = ImageMemoryCache()

    private static let maxConcurrentDownloads = 4
    private static let maxImageBytes = 10 * 1024 * 1024

    // NSCache is thread-safe, so views can read it synchronously while building (see cachedImage).
    private nonisolated(unsafe) let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 220
        c.totalCostLimit = 96 * 1024 * 1024
        return c
    }()

    private struct InFlightEntry {
        let task: Task<NSImage?, Never>
        var waiters: Set<UUID>
    }

    private var inFlight: [String: InFlightEntry] = [:]
    private var activeDownloads: Int = 0
    private var slotWaiters: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []

    private func acquireSlot() async -> Bool {
        if Task.isCancelled { return false }
        if activeDownloads < Self.maxConcurrentDownloads {
            activeDownloads += 1
            return true
        }
        let waiterID = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                } else {
                    slotWaiters.append((id: waiterID, continuation: continuation))
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(id: waiterID) }
        }
    }

    private func cancelWaiter(id: UUID) {
        if let idx = slotWaiters.firstIndex(where: { $0.id == id }) {
            let entry = slotWaiters.remove(at: idx)
            entry.continuation.resume(returning: false)
        }
    }

    private func releaseSlot() {
        if !slotWaiters.isEmpty {
            let next = slotWaiters.removeFirst()
            next.continuation.resume(returning: true)
        } else {
            activeDownloads = max(0, activeDownloads - 1)
        }
    }

    private func removeWaiter(_ waiterID: UUID, key: String, cancelIfEmpty: Bool) {
        guard var entry = inFlight[key] else { return }
        guard entry.waiters.remove(waiterID) != nil else { return }
        if entry.waiters.isEmpty {
            if cancelIfEmpty {
                entry.task.cancel()
            }
            inFlight[key] = nil
        } else {
            inFlight[key] = entry
        }
    }

    private nonisolated func cacheKey(for url: URL, maxPixelSize: Int) -> String {
        "\(url.absoluteString)#\(maxPixelSize)"
    }

    nonisolated func cachedImage(for url: URL, maxPixelSize: Int = 480) -> NSImage? {
        guard HTMLUtilities.isWebURL(url) else { return nil }
        return cache.object(forKey: cacheKey(for: url, maxPixelSize: maxPixelSize) as NSString)
    }

    func loadImage(from url: URL, maxPixelSize: Int = 480) async -> NSImage? {
        guard HTMLUtilities.isWebURL(url), !Task.isCancelled else { return nil }

        let key = cacheKey(for: url, maxPixelSize: maxPixelSize)
        if let existing = cache.object(forKey: key as NSString) {
            return existing
        }

        let waiterID = UUID()
        let downloadTask: Task<NSImage?, Never>

        if var existingEntry = inFlight[key] {
            existingEntry.waiters.insert(waiterID)
            inFlight[key] = existingEntry
            downloadTask = existingEntry.task
        } else {
            let newTask = Task<NSImage?, Never> {
                guard await self.acquireSlot() else { return nil }
                defer { self.releaseSlot() }
                guard !Task.isCancelled else { return nil }

                var request = URLRequest(url: url)
                request.timeoutInterval = 8
                request.setValue("AIBrief/1.0 (macOS)", forHTTPHeaderField: "User-Agent")

                do {
                    let (data, response) = try await URLSession.shared.data(for: request)
                    guard !Task.isCancelled,
                          let http = response as? HTTPURLResponse,
                          (200...299).contains(http.statusCode),
                          data.count > 256,
                          data.count <= Self.maxImageBytes else {
                        return nil
                    }

                    let decoded = await Task.detached(priority: .utility) {
                        Self.downsampleImage(data: data, maxPixelSize: maxPixelSize)
                    }.value

                    guard !Task.isCancelled, let decoded else { return nil }
                    cache.setObject(decoded.image, forKey: key as NSString, cost: decoded.byteCost)
                    return decoded.image
                } catch {
                    return nil
                }
            }
            inFlight[key] = InFlightEntry(task: newTask, waiters: [waiterID])
            downloadTask = newTask
        }

        return await withTaskCancellationHandler {
            let result = await downloadTask.value
            self.removeWaiter(waiterID, key: key, cancelIfEmpty: false)
            return result
        } onCancel: {
            Task { await self.removeWaiter(waiterID, key: key, cancelIfEmpty: true) }
        }
    }

    private nonisolated static func downsampleImage(data: Data, maxPixelSize: Int) -> (image: NSImage, byteCost: Int)? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        if let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) {
            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) {
                let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                let byteCost = max(1, cgImage.bytesPerRow * cgImage.height)
                return (image, byteCost)
            }
        }
        guard let fallback = NSImage(data: data) else { return nil }
        let estimated = max(1, Int(fallback.size.width * fallback.size.height) * 4)
        return (fallback, estimated)
    }
}

public struct ArticleThumbnailView: View {
    let article: NewsArticle
    let brandHex: String
    let isZoomed: Bool
    let maxPixelSize: Int
    let reduceMotion: Bool
    let overrideImageURL: URL?

    @State private var loadedImage: NSImage?

    private var effectiveImageURL: URL? {
        overrideImageURL ?? article.imageURL
    }

    public init(
        article: NewsArticle,
        brandHex: String = AnimaPalette.defaultBrandHex,
        isZoomed: Bool = false,
        maxPixelSize: Int = 480,
        reduceMotion: Bool = false,
        overrideImageURL: URL? = nil
    ) {
        self.article = article
        self.brandHex = brandHex
        self.isZoomed = isZoomed
        self.maxPixelSize = maxPixelSize
        self.reduceMotion = reduceMotion
        self.overrideImageURL = overrideImageURL
        let initialURL = overrideImageURL ?? article.imageURL
        _loadedImage = State(initialValue: initialURL.flatMap {
            ImageMemoryCache.shared.cachedImage(for: $0, maxPixelSize: maxPixelSize)
        })
    }

    public var body: some View {
        Color.clear
            .overlay {
                if let nsImage = loadedImage {
                    Image(nsImage: nsImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    ProceduralEditorialArt(
                        title: article.title,
                        sourceName: article.sourceName,
                        category: article.category,
                        brandHex: brandHex
                    )
                }
            }
            .clipped()
            .accessibilityHidden(true)
            .task(id: "\(article.id)-\(effectiveImageURL?.absoluteString ?? "none")-\(maxPixelSize)") {
                guard let url = effectiveImageURL else {
                    if loadedImage != nil { loadedImage = nil }
                    return
                }
                if let cached = ImageMemoryCache.shared.cachedImage(for: url, maxPixelSize: maxPixelSize) {
                    if loadedImage !== cached {
                        loadedImage = cached
                    }
                    return
                }
                if loadedImage != nil { loadedImage = nil }
                // Wait briefly before hitting the network so cards scrolled past rapidly cancel for free.
                try? await Task.sleep(for: .milliseconds(75))
                guard !Task.isCancelled else { return }
                let fetched = await ImageMemoryCache.shared.loadImage(from: url, maxPixelSize: maxPixelSize)
                if !Task.isCancelled, let fetched {
                    // Only network arrivals fade in; cached images render immediately so scrolling stays instant.
                    loadedImage = fetched
                }
            }
    }
}

/// Crisp editorial magazine cover fallback — zero Canvas, zero GeometryReader, zero blur.
public struct ProceduralEditorialArt: View {
    @Environment(\.colorScheme) private var scheme
    let sourceName: String
    let category: NewsCategory
    let brandHex: String

    public init(title: String, sourceName: String, category: NewsCategory, brandHex: String) {
        self.sourceName = sourceName
        self.category = category
        self.brandHex = brandHex
    }

    public var body: some View {
        let brand = Color(hex: brandHex)
        let monogram = NewsStore.sourceMonogram(for: sourceName)
        let isDark = scheme == .dark

        ZStack {
            LinearGradient(
                colors: [
                    AnimaPalette.artBaseDark(scheme),
                    AnimaPalette.artBaseDeep(scheme)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            LinearGradient(
                colors: [
                    brand.opacity(isDark ? 0.34 : 0.24),
                    brand.opacity(isDark ? 0.08 : 0.05),
                    Color.clear
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Large subtle serif monogram watermark anchored top-right
            Text(monogram)
                .font(.system(size: 62, weight: .bold, design: .serif))
                .foregroundStyle(brand.opacity(isDark ? 0.16 : 0.14))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.top, 4)
                .padding(.trailing, 14)

            // Subtle editorial accent bar + category icon centered-left
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(brand)
                        .frame(width: 24, height: 3)

                    Image(systemName: category.symbolName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(brand.opacity(isDark ? 0.85 : 0.78))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(14)
        }
        .accessibilityHidden(true)
    }
}
