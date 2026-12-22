import Foundation

actor FavoriteCloudSyncCoordinator {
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

    static func merge(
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
