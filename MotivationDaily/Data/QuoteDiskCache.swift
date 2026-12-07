import Foundation
import OSLog

/// Persistent disk cache for quote catalog items in Motivation Daily.
/// Persists fetched quotes to disk atomically to ensure truthful offline catalog behavior.
final class QuoteDiskCache: @unchecked Sendable {
    static let shared = QuoteDiskCache()
    private static let signposter = OSSignposter(
        subsystem: "com.anurag.MotivationDaily",
        category: "QuoteDiskCache"
    )
    private let fileURL: URL
    private let lock = NSLock()

    init(directory: URL? = nil) {
        let root = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let cacheDir = root.appendingPathComponent("QuoteCatalogCache-v1", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        self.fileURL = cacheDir.appendingPathComponent("quotes.json")
    }

    var entryCount: Int {
        load().count
    }

    var fileSizeBytes: Int {
        lock.lock()
        defer { lock.unlock() }
        return (try? Data(contentsOf: fileURL))?.count ?? 0
    }

    var formattedFileSize: String {
        let bytes = fileSizeBytes
        guard bytes > 0 else { return "0 KB" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    func save(_ quotes: [Quote]) {
        guard !quotes.isEmpty else { return }
        let interval = Self.signposter.beginInterval("QuoteDiskCacheSave")
        defer { Self.signposter.endInterval("QuoteDiskCacheSave", interval) }
        lock.lock()
        defer { lock.unlock() }
        var current = loadUnlocked()
        current.append(contentsOf: quotes)

        var seen = Set<String>()
        var deduped: [Quote] = []
        for q in current.reversed() {
            let key = (q.text + "|" + (q.author ?? "")).lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                deduped.append(q)
            }
        }
        let capped = Array(deduped.reversed().suffix(300))
        if let data = try? JSONEncoder().encode(capped) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func load() -> [Quote] {
        let interval = Self.signposter.beginInterval("QuoteDiskCacheLoad")
        defer { Self.signposter.endInterval("QuoteDiskCacheLoad", interval) }
        lock.lock()
        defer { lock.unlock() }
        return loadUnlocked()
    }

    private func loadUnlocked() -> [Quote] {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Quote].self, from: data) else {
            return []
        }
        return decoded
    }

    func load(category: CategoryKey?) -> Quote? {
        let quotes = load()
        guard !quotes.isEmpty else { return nil }
        if let category {
            let matching = quotes.filter { $0.categoryKey == category }
            if !matching.isEmpty { return matching.randomElement() }
        }
        return quotes.randomElement()
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        try? FileManager.default.removeItem(at: fileURL)
    }
}
