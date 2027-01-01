import SwiftUI
import AuthKit
import DesignTokensKit
import LocalizationKit
import UIComponentsKit

struct MotivationLaunchView<Content: View>: View {
    let content: (Bool, Binding<URL?>, Binding<URL?>) -> Content
    @Environment(\.openURL) private var openURL
    @State private var authenticationEnabled = AppRuntime.authenticationEnabled
    @State private var pendingCallbackURL: URL?
    @State private var pendingSSORequestURL: URL?
    @State private var pendingQuoteID: String?

    init(@ViewBuilder content: @escaping (Bool, Binding<URL?>, Binding<URL?>) -> Content) { self.content = content }
    init(@ViewBuilder content: @escaping (Bool, Binding<URL?>) -> Content) {
        self.content = { enabled, callbackURL, _ in content(enabled, callbackURL) }
    }
    init(@ViewBuilder content: @escaping (Bool) -> Content) {
        self.content = { enabled, _, _ in content(enabled) }
    }

    #if DEBUG
    @State private var showingLaunchSettings = !AppRuntime.isShowcaseLaunch
    @State private var showingSettingsSheet = false
    @State private var configurationID = UUID()
    #endif

    var body: some View {
        #if DEBUG
        Group {
            if showingLaunchSettings {
                NavigationStack {
                    DeveloperSettingsView(buttonTitle: String(\CommonStrings.developerOpenApp)) {
                        authenticationEnabled = AppRuntime.authenticationEnabled; showingLaunchSettings = false
                    }
                }
            } else {
                VStack(spacing: \.zero) {
                    if AppRuntime.isShowcaseMode { ShowcaseBadgeView { showingSettingsSheet = true } }
                    content(authenticationEnabled, $pendingCallbackURL, $pendingSSORequestURL).id(configurationID)
                }
                .sheet(isPresented: $showingSettingsSheet) {
                    NavigationStack {
                        DeveloperSettingsView(buttonTitle: String(\CommonStrings.close)) {
                            showingSettingsSheet = false
                            authenticationEnabled = AppRuntime.authenticationEnabled
                            configurationID = UUID()
                        }
                    }
                }
            }
        }
        .onOpenURL { handleOpenURL($0) }
        .background(DebugSettingsPresenter(isLaunchSettingsVisible: showingLaunchSettings) {
            authenticationEnabled = AppRuntime.authenticationEnabled; configurationID = UUID()
        })
        #else
        content(authenticationEnabled, $pendingCallbackURL, $pendingSSORequestURL)
            .onOpenURL { handleOpenURL($0) }
        #endif
    }

    private func handleOpenURL(_ url: URL) {
        #if DEBUG
        AppDeepLinkRouter.handle(
            url, showingLaunchSettings: $showingLaunchSettings, showingSettingsSheet: $showingSettingsSheet,
            authenticationEnabled: $authenticationEnabled,
            pendingCallbackURL: $pendingCallbackURL, pendingSSORequestURL: $pendingSSORequestURL,
            onQuoteDeepLink: { pendingQuoteID = $0 },
            openURL: { openURL($0) }
        )
        #else
        AppDeepLinkRouter.handle(
            url, showingLaunchSettings: .constant(false),
            authenticationEnabled: $authenticationEnabled,
            pendingCallbackURL: $pendingCallbackURL, pendingSSORequestURL: $pendingSSORequestURL,
            onQuoteDeepLink: { pendingQuoteID = $0 },
            openURL: { openURL($0) }
        )
        #endif
    }
}
