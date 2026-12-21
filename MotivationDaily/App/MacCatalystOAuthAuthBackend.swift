#if targetEnvironment(macCatalyst)
import AuthenticationServices
import AuthKit
import Foundation
import UIKit

final class MacCatalystOAuthAuthBackend: AuthBackend, @unchecked Sendable {
    private let inner: any AuthBackend
    private let supabaseURL: URL?

    init(inner: any AuthBackend, bundle: Bundle = .main) {
        self.inner = inner
        let rawURL = bundle.object(forInfoDictionaryKey: "SUPABASE_URL") as? String
        self.supabaseURL = rawURL.flatMap { URL(string: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    func signIn(email: String, password: String) async throws -> AuthUser {
        try await inner.signIn(email: email, password: password)
    }

    func signUp(email: String, password: String) async throws -> Bool {
        try await inner.signUp(email: email, password: password)
    }

    func currentUser() async throws -> AuthUser? {
        try await inner.currentUser()
    }

    func refreshSession() async throws {
        try await inner.refreshSession()
    }

    func events() async -> AsyncStream<AuthSessionEvent> {
        await inner.events()
    }

    func requestPasswordReset(email: String, redirectTo: URL) async throws {
        try await inner.requestPasswordReset(email: email, redirectTo: redirectTo)
    }

    func requestPasswordReset(email: String) async throws {
        try await inner.requestPasswordReset(email: email)
    }

    func updatePassword(_ password: String) async throws {
        try await inner.updatePassword(password)
    }

    func signIn(provider: AuthProvider, redirectTo: URL) async throws -> AuthUser {
        guard let supabaseURL,
              var components = URLComponents(
                  url: supabaseURL.appendingPathComponent("auth/v1/authorize"),
                  resolvingAgainstBaseURL: false
              ) else {
            return try await inner.signIn(provider: provider, redirectTo: redirectTo)
        }

        let providerName: String
        switch provider {
        case .google: providerName = "google"
        case .github: providerName = "github"
        case .apple: providerName = "apple"
        }
        components.queryItems = [
            URLQueryItem(name: "provider", value: providerName),
            URLQueryItem(name: "redirect_to", value: redirectTo.absoluteString)
        ]
        guard let authURL = components.url, let scheme = redirectTo.scheme else {
            return try await inner.signIn(provider: provider, redirectTo: redirectTo)
        }

        let callbackURL = try await runWebAuthSession(url: authURL, callbackScheme: scheme)
        return try await inner.handleCallback(callbackURL)
    }

    func handleCallback(_ url: URL) async throws -> AuthUser {
        try await inner.handleCallback(url)
    }

    func signOut() async throws {
        try await inner.signOut()
    }

    func deleteAccount() async throws {
        try await inner.deleteAccount()
    }

    func updateProfile(email: String?, firstName: String?, lastName: String?, phone: String?) async throws -> AuthUser {
        try await inner.updateProfile(email: email, firstName: firstName, lastName: lastName, phone: phone)
    }

    func updateProfile(firstName: String?, lastName: String?, phone: String?) async throws -> AuthUser {
        try await inner.updateProfile(firstName: firstName, lastName: lastName, phone: phone)
    }

    func sendPasswordResetOTP(email: String?, phone: String?) async throws {
        try await inner.sendPasswordResetOTP(email: email, phone: phone)
    }

    func verifyPasswordResetOTP(email: String?, phone: String?, token: String) async throws {
        try await inner.verifyPasswordResetOTP(email: email, phone: phone, token: token)
    }

    func changePassword(currentPassword: String, newPassword: String, otpCode: String) async throws {
        try await inner.changePassword(currentPassword: currentPassword, newPassword: newPassword, otpCode: otpCode)
    }

    func changePassword(currentPassword: String, newPassword: String) async throws {
        try await inner.changePassword(currentPassword: currentPassword, newPassword: newPassword)
    }

    func verifyCurrentPassword(_ password: String) async throws {
        try await inner.verifyCurrentPassword(password)
    }

    func signOutGlobal() async throws {
        try await inner.signOutGlobal()
    }

    func signOutOthers() async throws {
        try await inner.signOutOthers()
    }

    func signInWithSSOTicket(_ ticket: SSOHandoffTicket) async throws -> AuthUser {
        try await inner.signInWithSSOTicket(ticket)
    }

    func currentSessionSnapshot() async throws -> AuthSessionSnapshot? {
        try await inner.currentSessionSnapshot()
    }

    func validateSession() async throws -> AuthUser? {
        try await inner.validateSession()
    }

    private func runWebAuthSession(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.main.async {
                let provider = PresentationContextProvider()
                let session = ASWebAuthenticationSession(
                    url: url,
                    callbackURLScheme: callbackScheme
                ) { callbackURL, error in
                    _ = provider
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let callbackURL {
                        continuation.resume(returning: callbackURL)
                    } else {
                        continuation.resume(throwing: CancellationError())
                    }
                }
                session.presentationContextProvider = provider
                session.prefersEphemeralWebBrowserSession = false
                if !session.start() {
                    continuation.resume(throwing: CancellationError())
                }
            }
        }
    }
}

@MainActor
private final class PresentationContextProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }
}
#endif
