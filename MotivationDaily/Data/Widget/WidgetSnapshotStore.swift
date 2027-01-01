import Foundation

struct WidgetQuoteSnapshot: Codable, Equatable, Sendable {
    let quoteID: String
    let text: String
    let author: String
    let category: String
    let wallpaperURL: String?
    let updatedAt: Date

    var deepLinkURL: URL? {
        AppDeepLinkRouter.quoteURL(forQuoteID: quoteID)
    }
}

protocol WidgetSnapshotStoring: Sendable {
    func saveSnapshot(_ snapshot: WidgetQuoteSnapshot) throws
    func loadSnapshot() -> WidgetQuoteSnapshot?
    func clearSnapshot()
}

final class AppGroupWidgetSnapshotStore: WidgetSnapshotStoring, @unchecked Sendable {
    static let defaultSuiteName = "group.com.anurag.motivationdaily"
    static let snapshotKey = "widget.dailyQuoteSnapshot.v1"

    private let defaults: UserDefaults
    private let lock = NSLock()
    private let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        return enc
    }()
    private let decoder: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    init(suiteName: String = AppGroupWidgetSnapshotStore.defaultSuiteName) {
        self.defaults = UserDefaults(suiteName: suiteName) ?? .standard
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func saveSnapshot(_ snapshot: WidgetQuoteSnapshot) throws {
        let data = try encoder.encode(snapshot)
        lock.lock()
        defaults.set(data, forKey: Self.snapshotKey)
        lock.unlock()
    }

    func loadSnapshot() -> WidgetQuoteSnapshot? {
        lock.lock()
        let data = defaults.data(forKey: Self.snapshotKey)
        lock.unlock()
        guard let data else { return nil }
        return try? decoder.decode(WidgetQuoteSnapshot.self, from: data)
    }

    func clearSnapshot() {
        lock.lock()
        defaults.removeObject(forKey: Self.snapshotKey)
        lock.unlock()
    }
}
