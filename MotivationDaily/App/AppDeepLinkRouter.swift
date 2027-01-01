import Foundation
import SwiftUI
import AuthKit

enum AppDeepLinkAction: Equatable, Sendable {
    case callback(URL)
    case ssoAuthorize(URL)
    case bounceUnavailable(URL)
    case quoteDetail(String)
    case ignored
}

enum AppDeepLinkRouter {
    static func route(
        _ url: URL,
        configuration: AppAuthConfiguration? = .fromBundle(),
        authenticationEnabled: Bool = AppRuntime.authenticationEnabled
    ) -> AppDeepLinkAction {
        if isAuthOrSSOCallback(url, configuration: configuration) {
            guard authenticationEnabled, configuration != nil else {
                return .ignored
            }
            return .callback(url)
        }
        if let quoteID = parseQuoteDeepLink(url) {
            return .quoteDetail(quoteID)
        }
        guard let request = parseIncomingSSORequest(url) else {
            return .ignored
        }
        guard authenticationEnabled, configuration != nil else {
            guard let fallbackURL = unavailableCallbackURL(
                base: request.callbackURL,
                state: request.state
            ) else {
                return .ignored
            }
            return .bounceUnavailable(fallbackURL)
        }
        return .ssoAuthorize(url)
    }

    @MainActor
    static func handle(
        _ url: URL,
        showingLaunchSettings: Binding<Bool>,
        showingSettingsSheet: Binding<Bool> = .constant(false),
        runtimeAuthenticationEnabled: Bool = AppRuntime.authenticationEnabled,
        authenticationEnabled: Binding<Bool>,
        pendingCallbackURL: Binding<URL?>,
        pendingSSORequestURL: Binding<URL?>,
        configuration: AppAuthConfiguration? = .fromBundle(),
        onQuoteDeepLink: ((String) -> Void)? = nil,
        openURL: (URL) -> Void
    ) {
        let wasAuthGateMounted = authenticationEnabled.wrappedValue && !showingLaunchSettings.wrappedValue
        let isEnabled = showingLaunchSettings.wrappedValue
            ? runtimeAuthenticationEnabled
            : authenticationEnabled.wrappedValue

        switch route(url, configuration: configuration, authenticationEnabled: isEnabled) {
        case .callback(let callbackURL):
            if !wasAuthGateMounted { pendingCallbackURL.wrappedValue = callbackURL }
            if showingLaunchSettings.wrappedValue {
                authenticationEnabled.wrappedValue = true
                showingLaunchSettings.wrappedValue = false
            }
            showingSettingsSheet.wrappedValue = false
        case .ssoAuthorize(let requestURL):
            if !wasAuthGateMounted { pendingSSORequestURL.wrappedValue = requestURL }
            if showingLaunchSettings.wrappedValue {
                authenticationEnabled.wrappedValue = true
                showingLaunchSettings.wrappedValue = false
            }
            showingSettingsSheet.wrappedValue = false
        case .bounceUnavailable(let fallbackURL):
            openURL(fallbackURL)
        case .quoteDetail(let quoteID):
            showingSettingsSheet.wrappedValue = false
            onQuoteDeepLink?(quoteID)
        case .ignored:
            break
        }
    }

    private static func isAuthOrSSOCallback(_ url: URL, configuration: AppAuthConfiguration?) -> Bool {
        if configuration?.accepts(url) == true {
            return true
        }
        let expectedScheme = (
            configuration?.callbackURL.scheme ?? EcosystemAppID.motivationDaily.callbackScheme
        ).lowercased()
        return url.scheme?.lowercased() == expectedScheme
            && url.host?.lowercased() == "sso"
            && url.path == "/callback"
    }

    private static func parseIncomingSSORequest(_ url: URL) -> SSOAuthorizationRequest? {
        guard url.scheme?.lowercased() == EcosystemAppID.motivationDaily.scheme.lowercased(),
              url.host?.lowercased() == "sso",
              url.path == "/authorize",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems else {
            return nil
        }
        let query = Dictionary(items.compactMap { item in
            item.value.map { (item.name, $0) }
        }, uniquingKeysWith: { _, latest in latest })

        guard let callerRaw = query["caller"],
              let caller = EcosystemAppID(rawValue: callerRaw),
              caller != .motivationDaily,
              let callbackRaw = query["callback"],
              let callbackURL = URL(string: callbackRaw),
              callbackURL.scheme?.lowercased() == caller.callbackScheme.lowercased(),
              callbackURL.host?.lowercased() == "sso",
              callbackURL.path == "/callback",
              callbackURL.user == nil,
              callbackURL.password == nil,
              callbackURL.port == nil,
              callbackURL.query == nil,
              callbackURL.fragment == nil,
              let nonce = query["nonce"], !nonce.isEmpty,
              let state = query["state"], !state.isEmpty else {
            return nil
        }
        return SSOAuthorizationRequest(
            caller: caller,
            callbackURL: callbackURL,
            nonce: nonce,
            state: state
        )
    }

    private static func unavailableCallbackURL(base: URL, state: String) -> URL? {
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "error", value: "unavailable"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "source", value: EcosystemAppID.motivationDaily.rawValue)
        ]
        return components?.url
    }

    static func parseQuoteDeepLink(_ url: URL) -> String? {
        guard url.scheme?.lowercased() == EcosystemAppID.motivationDaily.scheme.lowercased(),
              url.host?.lowercased() == "quote" else {
            return nil
        }
        let segments = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard segments.count == 1, let rawID = segments.first else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard rawID.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return rawID
    }

    static func quoteURL(forQuoteID quoteID: String) -> URL? {
        let trimmed = quoteID.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard !trimmed.isEmpty, trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return nil
        }
        return URL(string: "\(EcosystemAppID.motivationDaily.scheme)://quote/\(trimmed)")
    }
}
