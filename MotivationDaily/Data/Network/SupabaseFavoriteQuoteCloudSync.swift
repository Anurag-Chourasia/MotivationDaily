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
