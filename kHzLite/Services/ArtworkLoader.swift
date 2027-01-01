import Foundation
import MediaPlayer
import UIKit

/// Thread-safe artwork cache with a two-level (memory + disk) cache and background
/// decoding. Disk caching persists downsampled artwork between launches so grids,
/// slideshows and Now Playing open without re-decoding every cover from scratch.
///
/// `cachedImage` lets views initialise with an already-warm image synchronously so
/// prewarmed thumbnails (and the preloaded Now Playing backdrop) appear on the very
/// first frame without waiting for an async hop.
final class ArtworkLoader: @unchecked Sendable {
    static let shared = ArtworkLoader()

    private let cache = NSCache<NSString, UIImage>()
    private let decodeQueue = DispatchQueue(
        label: "com.khzlite.artwork",
        qos: .userInitiated,
        attributes: .concurrent
    )
    private let diskQueue = DispatchQueue(label: "com.khzlite.artwork.disk", qos: .utility)
    private let cacheDirectory: URL?
    private let diskLock = NSLock()
    private var diskWrites = 0
    private let maxDiskBytes = 160 * 1024 * 1024

    private init() {
        cache.countLimit = 240
        cache.totalCostLimit = 96 * 1024 * 1024
        let directory = FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("ArtworkCache", isDirectory: true)
        if let directory {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        cacheDirectory = directory
    }

    private func cacheKey(for item: MPMediaItem, pixelSize: CGFloat) -> NSString {
        "\(item.persistentID)-\(Int(pixelSize.rounded()))" as NSString
    }

    private func fileURL(for item: MPMediaItem, pixelSize: CGFloat) -> URL? {
        guard let cacheDirectory else { return nil }
        let id: UInt64 = item.persistentID != 0
            ? item.persistentID
            : syntheticMediaID("\(item.title ?? "")|\(item.albumTitle ?? "")|\(item.artist ?? "")")
        return cacheDirectory.appendingPathComponent("\(id)-\(Int(pixelSize.rounded())).jpg")
    }

    private func loadDiskImage(at url: URL?, key: NSString) -> UIImage? {
        guard let url, let diskImage = UIImage(contentsOfFile: url.path) else { return nil }
        let decoded = forceDecoded(diskImage)
        storeInMemory(decoded, key: key)
        return decoded
    }

    private func cachedImageFromDisk(for item: MPMediaItem, pixelSize: CGFloat) -> UIImage? {
        loadDiskImage(
            at: fileURL(for: item, pixelSize: pixelSize),
            key: cacheKey(for: item, pixelSize: pixelSize)
        )
    }

    /// Synchronous memory-cache lookup with a disk-cache fallback so artwork can
    /// render on the very first frame after a cold launch.
    func cachedImage(for item: MPMediaItem?, pixelSize: CGFloat) -> UIImage? {
        guard let item else { return nil }
        let key = cacheKey(for: item, pixelSize: pixelSize)
        if let cached = cache.object(forKey: key) {
            return cached
        }
        return cachedImageFromDisk(for: item, pixelSize: pixelSize)
    }

    /// Synchronous lookup that falls back to other cached sizes for the same item,
    /// so a view can render artwork immediately while the preferred size loads.
    func cachedImage(
        for item: MPMediaItem?,
        pixelSize: CGFloat,
        fallbackSizes: [CGFloat]
    ) -> UIImage? {
        guard let item else { return nil }
        let exactKey = cacheKey(for: item, pixelSize: pixelSize)
        if let exact = cache.object(forKey: exactKey) {
            return exact
        }
        if let exactDisk = cachedImageFromDisk(for: item, pixelSize: pixelSize) {
            return exactDisk
        }
        for size in fallbackSizes {
            let key = cacheKey(for: item, pixelSize: size)
            if let image = cache.object(forKey: key) {
                return image
            }
            if let diskImage = cachedImageFromDisk(for: item, pixelSize: size) {
                return diskImage
            }
        }
        return nil
    }

    private func localCacheKey(id: UInt64, pixelSize: CGFloat) -> NSString {
        "local-\(id)-\(Int(pixelSize.rounded()))" as NSString
    }

    private func localFileCacheKey(url: URL, id: UInt64, pixelSize: CGFloat) -> NSString {
        "local-file-\(id)-\(Int(pixelSize.rounded()))-\(url.lastPathComponent)" as NSString
    }

    private func localDiskFileURL(for key: NSString) -> URL? {
        guard let cacheDirectory else { return nil }
        return cacheDirectory.appendingPathComponent("local-\(syntheticMediaID(key as String)).jpg")
    }

    /// Synchronous memory-cache lookup for artwork embedded in app-folder files.
    func cachedImage(localData: Data?, id: UInt64, pixelSize: CGFloat) -> UIImage? {
        guard localData != nil else { return nil }
        return cache.object(forKey: localCacheKey(id: id, pixelSize: pixelSize))
    }

    /// Synchronous memory-cache lookup with a disk-cache fallback for cached local
    /// artwork files.
    func cachedImage(localFileURL: URL?, id: UInt64, pixelSize: CGFloat) -> UIImage? {
        guard let url = localFileURL else { return nil }
        let key = localFileCacheKey(url: url, id: id, pixelSize: pixelSize)
        if let cached = cache.object(forKey: key) {
            return cached
        }
        return loadDiskImage(at: localDiskFileURL(for: key), key: key)
    }

    /// Lazily loads and downsamples a cached local artwork file off the main thread.
    func image(localFileURL: URL?, id: UInt64, pixelSize: CGFloat) async -> UIImage? {
        guard let url = localFileURL else { return nil }
        let key = localFileCacheKey(url: url, id: id, pixelSize: pixelSize)
        if let cached = cache.object(forKey: key) {
            return cached
        }

        return await withCheckedContinuation { continuation in
            decodeQueue.async {
                if let cached = self.cache.object(forKey: key) {
                    continuation.resume(returning: cached)
                    return
                }
                let diskURL = self.localDiskFileURL(for: key)
                if let diskURL, let diskImage = UIImage(contentsOfFile: diskURL.path) {
                    let decoded = self.forceDecoded(diskImage)
                    self.storeInMemory(decoded, key: key)
                    continuation.resume(returning: decoded)
                    return
                }
                let data: Data?
                if url.isFileURL {
                    data = try? Data(contentsOf: url)
                } else {
                    data = self.remoteData(from: url)
                }
                guard let data, let source = UIImage(data: data) else {
                    continuation.resume(returning: nil)
                    return
                }
                let targetSize = Self.aspectFitSize(
                    for: source.size,
                    maxDimension: max(pixelSize, 1)
                )
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                format.opaque = true
                let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
                let decoded = renderer.image { _ in
                    source.draw(in: CGRect(origin: .zero, size: targetSize))
                }
                self.storeInMemory(decoded, key: key)
                if let diskURL, let cacheData = decoded.jpegData(compressionQuality: 0.95) {
                    self.diskQueue.async {
                        self.writeToDisk(cacheData, url: diskURL)
                    }
                }
                continuation.resume(returning: decoded)
            }
        }
    }

    private func remoteData(from url: URL) -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("Stash/1.0", forHTTPHeaderField: "User-Agent")
        let semaphore = DispatchSemaphore(value: 0)
        var result: Data?
        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                result = data
            }
            semaphore.signal()
        }
        task.resume()
        _ = semaphore.wait(timeout: .now() + 22)
        return result
    }

    /// Decodes and downsamples artwork embedded in an app-folder audio file.
    func image(localData: Data?, id: UInt64, pixelSize: CGFloat) async -> UIImage? {
        guard let data = localData else { return nil }
        let key = localCacheKey(id: id, pixelSize: pixelSize)

        if let cached = cache.object(forKey: key) {
            return cached
        }

        return await withCheckedContinuation { continuation in
            decodeQueue.async {
                if let cached = self.cache.object(forKey: key) {
                    continuation.resume(returning: cached)
                    return
                }
                guard let source = UIImage(data: data) else {
                    continuation.resume(returning: nil)
                    return
                }

                let targetSize = Self.aspectFitSize(
                    for: source.size,
                    maxDimension: max(pixelSize, 1)
                )
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                format.opaque = true
                let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
                let decoded = renderer.image { _ in
                    source.draw(in: CGRect(origin: .zero, size: targetSize))
                }
                self.storeInMemory(decoded, key: key)
                continuation.resume(returning: decoded)
            }
        }
    }

    private static func aspectFitSize(for size: CGSize, maxDimension: CGFloat) -> CGSize {
        let width = max(size.width, 1)
        let height = max(size.height, 1)
        let scale = min(1, maxDimension / max(width, height))
        return CGSize(
            width: max(1, (width * scale).rounded()),
            height: max(1, (height * scale).rounded())
        )
    }

    /// Returns the artwork from memory, then disk, otherwise decodes off the main
    /// thread and stores it in both caches.
    func image(for item: MPMediaItem?, pixelSize: CGFloat) async -> UIImage? {
        guard let item, let artwork = item.artwork else { return nil }
        let key = cacheKey(for: item, pixelSize: pixelSize)
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let diskURL = fileURL(for: item, pixelSize: pixelSize)

        return await withCheckedContinuation { continuation in
            decodeQueue.async {
                if let cached = self.cache.object(forKey: key) {
                    continuation.resume(returning: cached)
                    return
                }
                if let diskURL, let diskImage = UIImage(contentsOfFile: diskURL.path) {
                    let decoded = self.forceDecoded(diskImage)
                    self.storeInMemory(decoded, key: key)
                    continuation.resume(returning: decoded)
                    return
                }
                let size = CGSize(width: pixelSize, height: pixelSize)
                guard let image = artwork.image(at: size) else {
                    continuation.resume(returning: nil)
                    return
                }
                // Force bitmap decompression off the main thread so the first draw in
                // Now Playing / grids never decodes a large image on the UI thread.
                let decoded = self.forceDecoded(image)
                self.storeInMemory(decoded, key: key)
                if let diskURL, let data = image.jpegData(compressionQuality: 0.9) {
                    self.diskQueue.async {
                        self.writeToDisk(data, url: diskURL)
                    }
                }
                continuation.resume(returning: decoded)
            }
        }
    }

    /// Warms the memory cache for thumbnails likely to be requested soon.
    func prewarm(items: [MPMediaItem?], sizes: [CGFloat]) async {
        for item in items {
            guard !Task.isCancelled else { return }
            for size in sizes {
                _ = await image(for: item, pixelSize: size)
            }
        }
    }

    /// Warms the memory and disk caches for local-folder artwork at requested sizes.
    func prewarmLocalFiles(_ entries: [(url: URL, id: UInt64)], sizes: [CGFloat]) async {
        for entry in entries {
            guard !Task.isCancelled else { return }
            for size in sizes {
                _ = await image(localFileURL: entry.url, id: entry.id, pixelSize: size)
            }
        }
    }

    /// Drops only the in-memory cache; the disk cache stays available for the next launch.
    func clearMemoryCache() {
        cache.removeAllObjects()
    }

    private func storeInMemory(_ image: UIImage, key: NSString) {
        let cost = Int(image.size.width * image.scale * image.size.height * image.scale * 4)
        cache.setObject(image, forKey: key, cost: max(cost, 1))
    }

    private func forceDecoded(_ image: UIImage) -> UIImage {
        guard image.images == nil, image.cgImage != nil else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    private func writeToDisk(_ data: Data, url: URL) {
        guard (try? data.write(to: url, options: .atomic)) != nil else { return }
        diskLock.lock()
        diskWrites += 1
        let shouldTrim = diskWrites >= 40
        if shouldTrim { diskWrites = 0 }
        diskLock.unlock()
        if shouldTrim {
            trimDiskCache()
        }
    }

    /// Keeps the on-disk artwork cache bounded by evicting the oldest files.
    private func trimDiskCache() {
        guard let cacheDirectory else { return }
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        var entries: [(url: URL, date: Date, size: Int)] = []
        var total = 0
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else { continue }
            let size = values.fileSize ?? 0
            total += size
            entries.append((url: url, date: values.contentModificationDate ?? .distantPast, size: size))
        }
        guard total > maxDiskBytes else { return }

        for entry in entries.sorted(by: { $0.date < $1.date }) {
            if total <= maxDiskBytes { break }
            try? fm.removeItem(at: entry.url)
            total -= entry.size
        }
    }
}
