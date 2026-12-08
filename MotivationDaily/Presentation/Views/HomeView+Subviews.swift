import SwiftUI
import AuthKit
import AuthKitUI
import DesignTokensKit
import LocalizationKit

extension HomeView {
    var feedContainer: some View {
        HomeFeedContainerView(
            activeDepth: activeDepth, scrollOffset: scrollOffset,
            selectedCategory: selectedCategory, selectedRatio: selectedRatio,
            visualEffectsReduced: visualEffectsReduced,
            isConnected: networkMonitor.isConnected,
            hasError: pageVM.refreshError != nil,
            isEmpty: categories.isEmpty && initialBootHasRun,
            cachedContent: { depth in
                let clamped = clampedDepth(depth, for: selectedCategory)
                return cachedContent(category: selectedCategory, depth: clamped, ratio: selectedRatio)
            },
            isFavorited: { quoteVM.isFavorited(quote: $0) },
            onSelectRatio: { selectRatio($0) },
            onToggleFavorite: { toggleFavorite(for: $0) },
            onShare: { shareContent($0) },
            onRetry: { loadCurrentCoordinate(forceFetch: true) },
            onPrewarmCell: {
                let clamped = clampedDepth($0, for: selectedCategory)
                prewarmCell(category: selectedCategory, depth: clamped, ratio: selectedRatio)
            }
        )
    }

    var topChromeView: some View {
        HomeTopChromeView(
            selectedAccentTheme: selectedAccentTheme,
            user: user, sessionManager: sessionManager,
            tabs: categoryTabs, selectedCategory: selectedCategory,
            banner: (showConnectivityBanner, connectivityMessage, connectivityBannerIsWarning),
            namespace: categoryTabNamespace,
            actions: HomeTopChromeActions(
                onSelectTheme: { selectAccentTheme($0) }, onSelectCategory: { selectCategory($0) },
                onShowFavorites: { openFavorites() }, onShowAbout: { openAbout() },
                onShowUserSettings: { showUserSettings = true }, onRequestDeleteAccount: { requestDeleteAccount() }
            )
        )
    }

    @ViewBuilder
    var userSettingsSheetContent: some View {
        UserSettingsSheet(
            session: sessionManager,
            user: resolvedUser,
            isLoading: sessionManager?.isLoading ?? false,
            aboutConfiguration: UserSettingsAboutConfiguration(
                appName: String(\MotivationStrings.motivationAppName), version: AppRuntime.version,
                build: AppRuntime.build, disclaimerTitle: String(\MotivationStrings.profileDisclaimer),
                disclaimerText: String(\MotivationStrings.aboutDisclaimer),
                githubReadmeURL: URL(string: "https://github.com/Anurag-Chourasia/MotivationDaily#readme")
            ),
            currentAppScheme: "motivationdaily",
            onSaveProfileAsync: { email, first, last, phone in
                _ = try await sessionManager?.saveProfile(
                    email: email, firstName: first, lastName: last, phone: phone
                )
            },
            onSendOTP: {
                if let url = AppAuthConfiguration.fromBundle()?.callbackURL {
                    try await sessionManager?.requestPasswordReset(redirectTo: url)
                } else {
                    try await sessionManager?.requestPasswordReset()
                }
            },
            onVerifyCurrentPassword: { try await sessionManager?.verifyCurrentPassword($0) },
            onChangePassword: { current, new, otp in
                try await sessionManager?.changePassword(
                    currentPassword: current, newPassword: new, otpCode: otp
                )
            },
            onUpdatePassword: { try await sessionManager?.updatePasswordThrowing($0) },
            onSignOut: {
                Task {
                    if let sessionManager {
                        await sessionManager.signOut()
                        if sessionManager.state == .unauthenticated { showUserSettings = false }
                    } else {
                        showUserSettings = false
                    }
                }
            },
            onDeleteAccount: {
                Task {
                    if let sessionManager {
                        await sessionManager.deleteAccount()
                        if sessionManager.state == .unauthenticated {
                            quoteVM.clearAllFavorites()
                            showUserSettings = false
                        }
                    } else {
                        quoteVM.clearAllFavorites()
                        showUserSettings = false
                    }
                }
            },
            onDismiss: { showUserSettings = false },
            developerContent: { AboutView() }
        )
    }

    private var resolvedUser: AuthUser? {
        if case .authenticated(let u) = sessionManager?.state { return u } else { return user }
    }

    @ViewBuilder
    var shareSheetContent: some View {
        let active = sharingContent ?? pageVM.current
        ShareImageQuoteView(
            favorite: nil, favoriteImage: nil, quote: active?.quote,
            wallpaper: active?.image, layoutSize: shareLayoutSize(), imageLoader: imageLoader
        )
    }

    @ViewBuilder
    var deleteAccountButtons: some View {
        Button(\CommonStrings.accountDeleteConfirmationAction, role: .destructive) {
            Task {
                if let sessionManager {
                    await sessionManager.deleteAccount()
                    if sessionManager.state == .unauthenticated { quoteVM.clearAllFavorites() }
                } else {
                    quoteVM.clearAllFavorites()
                }
            }
        }
        Button(\CommonStrings.cancel, role: .cancel) {}
    }

    func dismissPresentedSheetsForSSOIfNeeded(_ url: URL) {
        guard sessionManager != nil else { return }
        let action = AppDeepLinkRouter.route(url, configuration: .fromBundle(), authenticationEnabled: true)
        guard case .ssoAuthorize = action else { return }
        showUserSettings = false
        showAboutDeveloper = false
        showShareSheet = false
        showFavorites = false
    }

    func cleanupTasks() {
        bannerHideTask?.cancel()
        visualEffectsRestoreTask?.cancel()
        cacheCoordinator.cancelAllFetchTasks()
    }
}
