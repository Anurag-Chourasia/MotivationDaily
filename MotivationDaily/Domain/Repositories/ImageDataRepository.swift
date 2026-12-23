import Foundation

protocol ImageDataRepository: Sendable {
    func fetchData(for url: URL) async throws -> Data
    func cachedData(for url: URL) async -> Data?
}

extension ImageDataRepository {
    func cachedData(for url: URL) async -> Data? { nil }
}
