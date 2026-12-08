import SwiftUI
import AuthKit
import DesignTokensKit
import LocalizationKit
import UIComponentsKit

struct MotivationLaunchView<Content: View>: View {
    let content: (Bool, Binding<URL?>) -> Content
    @State private var authenticationEnabled = AppRuntime.authenticationEnabled

    init(@ViewBuilder content: @escaping (Bool, Binding<URL?>) -> Content) { self.content = content }

    init(@ViewBuilder content: @escaping (Bool) -> Content) {
        self.content = { enabled, _ in content(enabled) }
    }

    #if DEBUG
    @State private var showingLaunchSettings = !AppRuntime.isShowcaseLaunch
    @State private var showingSettingsSheet = false
    @State private var configurationID = UUID()
    @State private var pendingCallbackURL: URL?
    #endif

    var body: some View {
        #if DEBUG
        Group {
            if showingLaunchSettings {
                NavigationStack {
                    DeveloperSettingsView(
                        buttonTitle: String(\CommonStrings.developerOpenApp),
                        cacheStatsProvider: { (QuoteDiskCache.shared.entryCount, QuoteDiskCache.shared.formattedFileSize) },
                        onClearCache: { QuoteDiskCache.shared.clear() }
                    ) {
                        authenticationEnabled = AppRuntime.authenticationEnabled
                        showingLaunchSettings = false
                    }
                }
            } else {
                VStack(spacing: \.zero) {
                    if AppRuntime.isShowcaseMode {
                        ShowcaseBadgeView { showingSettingsSheet = true }
                    }
                    content(authenticationEnabled, $pendingCallbackURL).id(configurationID)
                }
                .sheet(isPresented: $showingSettingsSheet) {
                    NavigationStack {
                        DeveloperSettingsView(
                            buttonTitle: String(\CommonStrings.close),
                            cacheStatsProvider: { (QuoteDiskCache.shared.entryCount, QuoteDiskCache.shared.formattedFileSize) },
                            onClearCache: { QuoteDiskCache.shared.clear() }
                        ) {
                            showingSettingsSheet = false
                            authenticationEnabled = AppRuntime.authenticationEnabled
                            configurationID = UUID()
                        }
                    }
                }
            }
        }
        .onOpenURL { handleDebugOpenURL($0) }
        .background(DebugSettingsPresenter(isLaunchSettingsVisible: showingLaunchSettings) {
            authenticationEnabled = AppRuntime.authenticationEnabled
            configurationID = UUID()
        })
        #else
        content(authenticationEnabled, .constant(nil))
        #endif
    }

    #if DEBUG
    private func handleDebugOpenURL(_ url: URL) {
        guard AppAuthConfiguration.fromBundle()?.accepts(url) == true else { return }
        pendingCallbackURL = url
        if showingLaunchSettings && AppRuntime.authenticationEnabled {
            authenticationEnabled = true
            showingLaunchSettings = false
        }
    }
    #endif
}
