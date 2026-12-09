import XCTest
import SwiftUI
import AuthKit
@testable import MotivationDaily

@MainActor
final class AppDeepLinkRouterTests: XCTestCase {
    private var sampleConfiguration: AppAuthConfiguration {
        AppAuthConfiguration(
            projectURL: URL(string: "https://example.supabase.co")!,
            publishableKey: "sb_publishable_test_key",
            callbackURL: URL(string: "motivationdaily-auth://auth/callback")!,
            storageKey: "com.anurag.MotivationDaily.supabase.session",
            providers: [.google, .github],
            appID: .motivationDaily,
            ssoAccessGroup: "M4HZKMDG75.com.anurag.ecosystem.sso"
        )
    }

    func testAuthAndSSOCallbacksRouteWhenEnabledAndConfiguredAndIgnoreOtherwise() throws {
        let authURL = try XCTUnwrap(URL(string: "motivationdaily-auth://auth/callback?code=abc123"))
        let successURL = try XCTUnwrap(
            URL(string: "motivationdaily-auth://sso/callback?nonce=n1&state=s1&source=mytv")
        )
        let unavailableURL = try XCTUnwrap(
            URL(string: "motivationdaily-auth://sso/callback?error=unavailable&state=s1&source=showbook")
        )
        let wrongSchemeURL = try XCTUnwrap(
            URL(string: "showbook-auth://sso/callback?nonce=n1&state=s1")
        )

        XCTAssertEqual(
            AppDeepLinkRouter.route(authURL, configuration: sampleConfiguration, authenticationEnabled: true),
            .callback(authURL)
        )
        XCTAssertEqual(
            AppDeepLinkRouter.route(authURL, configuration: sampleConfiguration, authenticationEnabled: false),
            .ignored
        )
        XCTAssertEqual(
            AppDeepLinkRouter.route(authURL, configuration: nil, authenticationEnabled: true),
            .ignored
        )

        XCTAssertEqual(
            AppDeepLinkRouter.route(successURL, configuration: sampleConfiguration, authenticationEnabled: true),
            .callback(successURL)
        )
        XCTAssertEqual(
            AppDeepLinkRouter.route(unavailableURL, configuration: sampleConfiguration, authenticationEnabled: true),
            .callback(unavailableURL)
        )
        XCTAssertEqual(
            AppDeepLinkRouter.route(successURL, configuration: sampleConfiguration, authenticationEnabled: false),
            .ignored
        )
        XCTAssertEqual(
            AppDeepLinkRouter.route(unavailableURL, configuration: nil, authenticationEnabled: true),
            .ignored
        )
        XCTAssertEqual(
            AppDeepLinkRouter.route(wrongSchemeURL, configuration: sampleConfiguration, authenticationEnabled: true),
            .ignored
        )
    }

    func testIncomingSSOAuthorizeRoutesToSSOAuthorizeWhenAuthenticationEnabled() throws {
        let myTVRequest = try XCTUnwrap(
            URL(string: "motivationdaily://sso/authorize?caller=mytv&callback=mytv-auth://sso/callback&nonce=n1&state=s1")
        )
        let showBookRequest = try XCTUnwrap(
            URL(
                string: "motivationdaily://sso/authorize?caller=showbook&callback=showbook-auth://sso/callback&nonce=n2&state=s2"
            )
        )

        XCTAssertEqual(
            AppDeepLinkRouter.route(myTVRequest, configuration: sampleConfiguration, authenticationEnabled: true),
            .ssoAuthorize(myTVRequest)
        )
        XCTAssertEqual(
            AppDeepLinkRouter.route(showBookRequest, configuration: sampleConfiguration, authenticationEnabled: true),
            .ssoAuthorize(showBookRequest)
        )
    }

    func testIncomingSSOAuthorizeBouncesUnavailableWhenDisabledOrUnconfigured() throws {
        let request = try XCTUnwrap(
            URL(
                string: "motivationdaily://sso/authorize?caller=mytv&callback=mytv-auth://sso/callback&nonce=n1&state=state-123"
            )
        )
        let disabledAction = AppDeepLinkRouter.route(
            request,
            configuration: sampleConfiguration,
            authenticationEnabled: false
        )
        let unconfiguredAction = AppDeepLinkRouter.route(
            request,
            configuration: nil,
            authenticationEnabled: true
        )

        for action in [disabledAction, unconfiguredAction] {
            guard case .bounceUnavailable(let fallbackURL) = action else {
                return XCTFail("Expected .bounceUnavailable, got \(action)")
            }
            let components = try XCTUnwrap(URLComponents(url: fallbackURL, resolvingAgainstBaseURL: false))
            XCTAssertEqual(components.scheme, "mytv-auth")
            XCTAssertEqual(components.host, "sso")
            XCTAssertEqual(components.path, "/callback")
            let query = Dictionary(
                uniqueKeysWithValues: (components.queryItems ?? []).compactMap { item in
                    item.value.map { (item.name, $0) }
                }
            )
            XCTAssertEqual(query["error"], "unavailable")
            XCTAssertEqual(query["state"], "state-123")
            XCTAssertEqual(query["source"], "motivationdaily")
        }
    }

    func testInvalidIncomingSSOAuthorizeRequestsAreRejected() throws {
        let invalidURLs = [
            "motivationdaily://sso/authorize?caller=evil&callback=evil-auth://sso/callback&nonce=n1&state=s1",
            "motivationdaily://sso/authorize?caller=motivationdaily&callback=motivationdaily-auth://sso/callback&nonce=n1&state=s1",
            "motivationdaily://sso/authorize?caller=mytv&callback=showbook-auth://sso/callback&nonce=n1&state=s1",
            "motivationdaily://sso/authorize?caller=mytv&callback=https://evil.example/sso/callback&nonce=n1&state=s1",
            "motivationdaily://sso/authorize?caller=mytv&callback=mytv-auth://other/callback&nonce=n1&state=s1",
            "motivationdaily://sso/authorize?caller=mytv&callback=mytv-auth://sso/other&nonce=n1&state=s1",
            "motivationdaily://sso/authorize?caller=mytv&callback=mytv-auth://sso/callback?extra=1&nonce=n1&state=s1",
            "motivationdaily://sso/authorize?caller=mytv&callback=mytv-auth://user@sso/callback&nonce=n1&state=s1",
            "motivationdaily://sso/authorize?caller=mytv&callback=mytv-auth://user:pass@sso/callback&nonce=n1&state=s1",
            "motivationdaily://sso/authorize?caller=mytv&callback=mytv-auth://sso:8080/callback&nonce=n1&state=s1",
            "motivationdaily://sso/authorize?caller=mytv&callback=mytv-auth://sso/callback&nonce=&state=s1",
            "motivationdaily://sso/authorize?caller=mytv&callback=mytv-auth://sso/callback&nonce=n1&state=",
            "motivationdaily://sso/authorize?caller=mytv&callback=mytv-auth://sso/callback&nonce=n1",
            "showbook://sso/authorize?caller=mytv&callback=mytv-auth://sso/callback&nonce=n1&state=s1",
            "motivationdaily://sso/unknown?caller=mytv&callback=mytv-auth://sso/callback&nonce=n1&state=s1",
            "motivationdaily://quotes/today"
        ]

        for raw in invalidURLs {
            let url = try XCTUnwrap(URL(string: raw))
            XCTAssertEqual(
                AppDeepLinkRouter.route(url, configuration: sampleConfiguration, authenticationEnabled: true),
                .ignored,
                "Expected \(raw) to be ignored when auth enabled"
            )
            XCTAssertEqual(
                AppDeepLinkRouter.route(url, configuration: sampleConfiguration, authenticationEnabled: false),
                .ignored,
                "Expected \(raw) to be ignored when auth disabled"
            )
            XCTAssertEqual(
                AppDeepLinkRouter.route(url, configuration: nil, authenticationEnabled: true),
                .ignored,
                "Expected \(raw) to be ignored when configuration is nil"
            )
        }
    }

    func testHandleUpdatesLaunchSettingsSheetAndBindingsConsistently() throws {
        let config = sampleConfiguration
        let ssoRequest = try XCTUnwrap(
            URL(
                string: "motivationdaily://sso/authorize?caller=mytv&callback=mytv-auth://sso/callback&nonce=n2&state=s2"
            )
        )
        let ssoCallback = try XCTUnwrap(
            URL(string: "motivationdaily-auth://sso/callback?nonce=n3&state=s3&source=showbook")
        )

        var showingLaunch = true
        var showingSheet = true
        var authEnabled = false
        var pendingCallback: URL?
        var pendingSSO: URL?
        var bounced: [URL] = []

        // 1. Launch settings visible & runtime auth disabled -> bounce unavailable, stay on launch settings
        AppDeepLinkRouter.handle(
            ssoRequest,
            showingLaunchSettings: Binding(get: { showingLaunch }, set: { showingLaunch = $0 }),
            showingSettingsSheet: Binding(get: { showingSheet }, set: { showingSheet = $0 }),
            runtimeAuthenticationEnabled: false,
            authenticationEnabled: Binding(get: { authEnabled }, set: { authEnabled = $0 }),
            pendingCallbackURL: Binding(get: { pendingCallback }, set: { pendingCallback = $0 }),
            pendingSSORequestURL: Binding(get: { pendingSSO }, set: { pendingSSO = $0 }),
            configuration: config,
            openURL: { bounced.append($0) }
        )
        XCTAssertTrue(showingLaunch)
        XCTAssertFalse(authEnabled)
        XCTAssertNil(pendingSSO)
        XCTAssertEqual(bounced.count, 1)
        XCTAssertTrue(bounced[0].absoluteString.contains("error=unavailable"))

        // 2. Launch settings visible & runtime auth enabled -> activate auth flow, dismiss sheet, queue SSO request
        bounced.removeAll()
        AppDeepLinkRouter.handle(
            ssoRequest,
            showingLaunchSettings: Binding(get: { showingLaunch }, set: { showingLaunch = $0 }),
            showingSettingsSheet: Binding(get: { showingSheet }, set: { showingSheet = $0 }),
            runtimeAuthenticationEnabled: true,
            authenticationEnabled: Binding(get: { authEnabled }, set: { authEnabled = $0 }),
            pendingCallbackURL: Binding(get: { pendingCallback }, set: { pendingCallback = $0 }),
            pendingSSORequestURL: Binding(get: { pendingSSO }, set: { pendingSSO = $0 }),
            configuration: config,
            openURL: { bounced.append($0) }
        )
        XCTAssertFalse(showingLaunch)
        XCTAssertFalse(showingSheet)
        XCTAssertTrue(authEnabled)
        XCTAssertEqual(pendingSSO, ssoRequest)
        XCTAssertTrue(bounced.isEmpty)

        // 3. Launch settings dismissed & auth enabled -> no duplicate dispatch, dismisses settings sheet
        pendingSSO = nil
        pendingCallback = nil
        showingSheet = true
        AppDeepLinkRouter.handle(
            ssoCallback,
            showingLaunchSettings: Binding(get: { showingLaunch }, set: { showingLaunch = $0 }),
            showingSettingsSheet: Binding(get: { showingSheet }, set: { showingSheet = $0 }),
            runtimeAuthenticationEnabled: true,
            authenticationEnabled: Binding(get: { authEnabled }, set: { authEnabled = $0 }),
            pendingCallbackURL: Binding(get: { pendingCallback }, set: { pendingCallback = $0 }),
            pendingSSORequestURL: Binding(get: { pendingSSO }, set: { pendingSSO = $0 }),
            configuration: config,
            openURL: { bounced.append($0) }
        )
        XCTAssertNil(pendingCallback)
        XCTAssertFalse(showingSheet)
        XCTAssertTrue(bounced.isEmpty)

        showingSheet = true
        AppDeepLinkRouter.handle(
            ssoRequest,
            showingLaunchSettings: Binding(get: { showingLaunch }, set: { showingLaunch = $0 }),
            showingSettingsSheet: Binding(get: { showingSheet }, set: { showingSheet = $0 }),
            runtimeAuthenticationEnabled: true,
            authenticationEnabled: Binding(get: { authEnabled }, set: { authEnabled = $0 }),
            pendingCallbackURL: Binding(get: { pendingCallback }, set: { pendingCallback = $0 }),
            pendingSSORequestURL: Binding(get: { pendingSSO }, set: { pendingSSO = $0 }),
            configuration: config,
            openURL: { bounced.append($0) }
        )
        XCTAssertNil(pendingSSO)
        XCTAssertFalse(showingSheet)
        XCTAssertTrue(bounced.isEmpty)

        // 4. Launch settings dismissed & authEnabled false -> respects authenticationEnabled even if runtime toggled
        authEnabled = false
        showingSheet = true
        AppDeepLinkRouter.handle(
            ssoRequest,
            showingLaunchSettings: Binding(get: { showingLaunch }, set: { showingLaunch = $0 }),
            showingSettingsSheet: Binding(get: { showingSheet }, set: { showingSheet = $0 }),
            runtimeAuthenticationEnabled: true,
            authenticationEnabled: Binding(get: { authEnabled }, set: { authEnabled = $0 }),
            pendingCallbackURL: Binding(get: { pendingCallback }, set: { pendingCallback = $0 }),
            pendingSSORequestURL: Binding(get: { pendingSSO }, set: { pendingSSO = $0 }),
            configuration: config,
            openURL: { bounced.append($0) }
        )
        XCTAssertNil(pendingSSO)
        XCTAssertTrue(showingSheet)
        XCTAssertEqual(bounced.count, 1)
        XCTAssertTrue(bounced[0].absoluteString.contains("error=unavailable"))
    }

    func testBundleAuthConfigurationAndSSOEntitlementMetadata() throws {
        let bundle = Bundle.main
        let config = try XCTUnwrap(AppAuthConfiguration.fromBundle(bundle))
        XCTAssertEqual(config.appID, .motivationDaily)
        XCTAssertEqual(config.ssoAccessGroup, "M4HZKMDG75.com.anurag.ecosystem.sso")
        XCTAssertEqual(
            bundle.object(forInfoDictionaryKey: "AUTH_SSO_ACCESS_GROUP") as? String,
            "M4HZKMDG75.com.anurag.ecosystem.sso"
        )

        XCTAssertEqual(EcosystemAppID.motivationDaily.scheme, "motivationdaily")
        XCTAssertEqual(EcosystemAppID.motivationDaily.callbackScheme, "motivationdaily-auth")

        let urlTypes = try XCTUnwrap(bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]])
        let schemes = Set(urlTypes.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] })
        XCTAssertTrue(schemes.contains("motivationdaily-auth"))
        XCTAssertTrue(schemes.contains("motivationdaily"))

        let querySchemes = Set(
            try XCTUnwrap(bundle.object(forInfoDictionaryKey: "LSApplicationQueriesSchemes") as? [String])
        )
        XCTAssertTrue(querySchemes.contains("showbook"))
        XCTAssertTrue(querySchemes.contains("mytv"))
    }
}
