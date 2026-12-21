import Foundation

protocol FavoriteQuoteCloudSyncing: Sendable {
    func pull(ownerID: UUID) async -> [FavoriteQuote]?
    @discardableResult
    func push(_ favorites: [FavoriteQuote], ownerID: UUID) async -> Bool
}

struct SupabaseFavoriteQuoteCloudSync: FavoriteQuoteCloudSyncing {
    private struct UserResponse: Codable {
        let userMetadata: UserMetadata?
        enum CodingKeys: String, CodingKey { case userMetadata = "user_metadata" }
    }

    private struct UserMetadata: Codable {
        let favoriteQuotes: [FavoriteQuote]?
        enum CodingKeys: String, CodingKey { case favoriteQuotes = "favorite_quotes" }
    }

    private struct UpdatePayload: Codable { let data: UserMetadata }

    private let session: URLSession
    private let baseURLString: String?
    private let apiKey: String?
    private let accessTokenProvider: (@Sendable (UUID) async -> String?)?

    init(
        session: URLSession = .shared,
        baseURLString: String?,
        apiKey: String?,
        accessTokenProvider: (@Sendable (UUID) async -> String?)? = nil
    ) {
        self.session = session
        self.baseURLString = baseURLString?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.apiKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.accessTokenProvider = accessTokenProvider
    }

    func pull(ownerID: UUID) async -> [FavoriteQuote]? {
        guard let config = validConfig(),
              let bearer = await accessTokenProvider?(ownerID), !bearer.isEmpty,
              let url = URL(string: "\(config.baseURL)/auth/v1/user") else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 6.0
        request.setValue(config.apiKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            let decoded = try JSONDecoder().decode(UserResponse.self, from: data)
            return decoded.userMetadata?.favoriteQuotes ?? []
        } catch {
            return nil
        }
    }

    @discardableResult
    func push(_ favorites: [FavoriteQuote], ownerID: UUID) async -> Bool {
        guard let config = validConfig(),
              let bearer = await accessTokenProvider?(ownerID), !bearer.isEmpty,
              let url = URL(string: "\(config.baseURL)/auth/v1/user") else { return false }

        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.timeoutInterval = 6.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.apiKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")

        do {
            request.httpBody = try JSONEncoder().encode(UpdatePayload(data: UserMetadata(favoriteQuotes: favorites)))
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return false }
            return (200..<300).contains(http.statusCode)
        } catch {
            return false
        }
    }

    private func validConfig() -> (baseURL: String, apiKey: String)? {
        guard let baseURLString, !baseURLString.isEmpty,
              let apiKey, !apiKey.isEmpty,
              !baseURLString.contains("$("), !apiKey.contains("$("),
              baseURLString.hasPrefix("http") else { return nil }
        return (baseURLString.trimmingCharacters(in: CharacterSet(charactersIn: "/")), apiKey)
    }
}

final class CloudSyncedFavoritesRepository: FavoritesRepository, @unchecked Sendable {
    private actor Coordinator {
        private var uploadTask: Task<Bool, Never>?

        func runSerializedPush(
            expectedRevision: Int,
            favorites: [FavoriteQuote],
            ownerID: UUID,
            cloudSync: any FavoriteQuoteCloudSyncing,
            currentRevision: @escaping @Sendable () -> Int,
            onCommitted: @escaping @Sendable (Int, Set<String>) -> Void
        ) async -> Bool {
            let previous = uploadTask
            let task = Task<Bool, Never> {
                _ = await previous?.value
                guard currentRevision() == expectedRevision else { return false }
                let pushed = await cloudSync.push(favorites, ownerID: ownerID)
                if pushed, currentRevision() == expectedRevision {
                    onCommitted(expectedRevision, Set(favorites.map(\.id)))
                }
                return pushed
            }
            uploadTask = task
            return await task.value
        }

        func awaitPendingUploads() async {
            _ = await uploadTask?.value
        }
    }

    private let local: any FavoritesRepository
    private let ownerID: UUID
    private let cloudSync: any FavoriteQuoteCloudSyncing
    private let defaults: UserDefaults
    private let coordinator = Coordinator()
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

    private func currentRevision() -> Int {
        lock.lock()
        let value = revision
        lock.unlock()
        return value
    }

    private func readSyncStateLocked() -> (baseline: Set<String>?, hasPending: Bool) {
        let baseline = (defaults.stringArray(forKey: baselineKey)).map(Set.init)
        let pending = defaults.bool(forKey: pendingKey)
        return (baseline, pending)
    }

    private func markCommitted(expectedRevision: Int, ids: Set<String>) {
        lock.lock()
        if revision == expectedRevision {
            defaults.set(ids.sorted(), forKey: baselineKey)
            defaults.set(false, forKey: pendingKey)
        }
        lock.unlock()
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

        Task { [weak self, coordinator, cloudSync, ownerID] in
            guard let self else { return }
            _ = await coordinator.runSerializedPush(
                expectedRevision: newRevision,
                favorites: favorites,
                ownerID: ownerID,
                cloudSync: cloudSync,
                currentRevision: { [weak self] in self?.currentRevision() ?? -1 },
                onCommitted: { [weak self] rev, ids in self?.markCommitted(expectedRevision: rev, ids: ids) }
            )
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

        let snapshot: (rev: Int, localItems: [FavoriteQuote], baseline: Set<String>?, hasPending: Bool) = try {
            lock.lock()
            defer { lock.unlock() }
            let items = try local.loadFavorites()
            let state = readSyncStateLocked()
            return (revision, items, state.baseline, state.hasPending)
        }()

        if snapshot.hasPending {
            _ = await coordinator.runSerializedPush(
                expectedRevision: snapshot.rev,
                favorites: snapshot.localItems,
                ownerID: ownerID,
                cloudSync: cloudSync,
                currentRevision: { [weak self] in self?.currentRevision() ?? -1 },
                onCommitted: { [weak self] rev, ids in self?.markCommitted(expectedRevision: rev, ids: ids) }
            )
            return try loadFavorites()
        }

        guard let remoteItems = await cloudSync.pull(ownerID: ownerID) else {
            return snapshot.localItems
        }

        let mergedResult: (rev: Int, items: [FavoriteQuote], needsPush: Bool)? = try {
            lock.lock()
            defer { lock.unlock() }
            guard revision == snapshot.rev else { return nil }
            let merged = Self.merge(local: snapshot.localItems, remote: remoteItems, baseline: snapshot.baseline)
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

        guard let result = mergedResult else {
            return try loadFavorites()
        }

        if result.needsPush {
            _ = await coordinator.runSerializedPush(
                expectedRevision: result.rev,
                favorites: result.items,
                ownerID: ownerID,
                cloudSync: cloudSync,
                currentRevision: { [weak self] in self?.currentRevision() ?? -1 },
                onCommitted: { [weak self] rev, ids in self?.markCommitted(expectedRevision: rev, ids: ids) }
            )
        }
        return result.items
    }

    private static func merge(
        local: [FavoriteQuote],
        remote: [FavoriteQuote],
        baseline: Set<String>?
    ) -> [FavoriteQuote] {
        let localByID = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
        let remoteByID = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        let localIDs = Set(localByID.keys)
        let remoteIDs = Set(remoteByID.keys)

        let keepIDs: Set<String>
        if let baseline {
            let added = localIDs.subtracting(baseline)
            let removed = baseline.subtracting(localIDs)
            keepIDs = remoteIDs.union(added).subtracting(removed)
        } else {
            keepIDs = localIDs.union(remoteIDs)
        }
        return keepIDs.sorted().compactMap { id in
            if let localItem = localByID[id] { return localItem }
            guard let remoteItem = remoteByID[id] else { return nil }
            return FavoriteQuote(
                id: remoteItem.id,
                text: remoteItem.text,
                author: remoteItem.author,
                source: remoteItem.source,
                categoryKey: remoteItem.categoryKey,
                imageURL: remoteItem.imageURL,
                localImagePath: nil,
                ratioRawValue: remoteItem.ratioRawValue,
                imageWidth: remoteItem.imageWidth,
                imageHeight: remoteItem.imageHeight,
                savedDate: remoteItem.savedDate
            )
        }
    }
}
