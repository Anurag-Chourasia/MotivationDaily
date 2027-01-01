import Foundation

final class CloudSyncedFavoritesRepository: FavoritesRepository, @unchecked Sendable {
    private let local: any FavoritesRepository
    private let ownerID: UUID
    private let cloudSync: any FavoriteQuoteCloudSyncing
    private let defaults: UserDefaults
    private let coordinator = FavoriteCloudSyncCoordinator()
    private let lock = NSLock()
    private var revision = 0

    private var baselineKey: String { "favSync.baseline.\(ownerID.uuidString.lowercased())" }
    private var pendingKey: String { "favSync.pending.\(ownerID.uuidString.lowercased())" }

    init(
        local: any FavoritesRepository,
        ownerID: UUID,
        cloudSync: any FavoriteQuoteCloudSyncing,
        defaults: UserDefaults = .standard
    ) {
        self.local = local
        self.ownerID = ownerID
        self.cloudSync = cloudSync
        self.defaults = defaults
    }

    func loadFavorites() throws -> [FavoriteQuote] {
        lock.lock()
        defer { lock.unlock() }
        return try local.loadFavorites()
    }

    func saveFavorites(_ favorites: [FavoriteQuote]) throws {
        lock.lock()
        let newRevision: Int
        do {
            try local.saveFavorites(favorites)
            revision += 1
            newRevision = revision
            defaults.set(true, forKey: pendingKey)
        } catch {
            lock.unlock()
            throw error
        }
        lock.unlock()

        Task { [weak self] in
            guard let self else { return }
            _ = await pushRevision(newRevision, favorites: favorites)
        }
    }

    func storeImageData(_ data: Data, for quoteID: String) throws -> String {
        try local.storeImageData(data, for: quoteID)
    }

    func removeImage(at localPath: String) {
        local.removeImage(at: localPath)
    }

    func resolveImageURL(for localPath: String) -> URL? {
        local.resolveImageURL(for: localPath)
    }

    func syncFromCloud() async throws -> [FavoriteQuote] {
        await coordinator.awaitPendingUploads()
        let snapshot = try readSyncSnapshot()

        if snapshot.hasPending {
            _ = await pushRevision(snapshot.rev, favorites: snapshot.localItems)
            return try loadFavorites()
        }

        guard let remoteItems = await cloudSync.pull(ownerID: ownerID) else {
            return snapshot.localItems
        }

        let mergedResult: (rev: Int, items: [FavoriteQuote], needsPush: Bool)? = try {
            lock.lock()
            defer { lock.unlock() }
            guard revision == snapshot.rev else { return nil }
            let merged = FavoriteCloudSyncCoordinator.merge(
                local: snapshot.localItems,
                remote: remoteItems,
                baseline: snapshot.baseline
            )
            if merged.map(\.id) != snapshot.localItems.map(\.id) {
                try local.saveFavorites(merged)
                revision += 1
            }
            let needsPush = merged.map(\.id) != remoteItems.map(\.id)
            if !needsPush {
                defaults.set(merged.map(\.id).sorted(), forKey: baselineKey)
                defaults.set(false, forKey: pendingKey)
            }
            return (revision, merged, needsPush)
        }()

        guard let result = mergedResult else { return try loadFavorites() }
        if result.needsPush {
            _ = await pushRevision(result.rev, favorites: result.items)
        }
        return result.items
    }

    private func readSyncSnapshot() throws -> (
        rev: Int, localItems: [FavoriteQuote], baseline: Set<String>?, hasPending: Bool
    ) {
        lock.lock()
        defer { lock.unlock() }
        let items = try local.loadFavorites()
        let baseline = defaults.stringArray(forKey: baselineKey).map(Set.init)
        return (revision, items, baseline, defaults.bool(forKey: pendingKey))
    }

    private func currentRevision() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return revision
    }

    private func markCommitted(expectedRevision: Int, ids: Set<String>) {
        lock.lock()
        if revision == expectedRevision {
            defaults.set(ids.sorted(), forKey: baselineKey)
            defaults.set(false, forKey: pendingKey)
        }
        lock.unlock()
    }

    private func pushRevision(_ expectedRevision: Int, favorites: [FavoriteQuote]) async -> Bool {
        await coordinator.runSerializedPush(
            expectedRevision: expectedRevision,
            favorites: favorites,
            ownerID: ownerID,
            cloudSync: cloudSync,
            currentRevision: { [weak self] in self?.currentRevision() ?? -1 },
            onCommitted: { [weak self] rev, ids in self?.markCommitted(expectedRevision: rev, ids: ids) }
        )
    }
}
