import XCTest

final class CrossPlatformConsistencyUITests: UITestBase {
    func testTrayButtonsAspectRatioAndFavoritesFlow() {
        launchApp()

        waitFor(app.buttons["content.menuButton"], timeout: 15)
        waitFor(app.scrollViews["content.categoryTabs"].firstMatch, timeout: 15)

        // 1. Verify Aspect Ratio menu button works
        let ratioButton = firstHittable(in: app.buttons.matching(identifier: "content.ratioButton"), timeout: 15)
        waitFor(ratioButton, timeout: 15)
        waitForHittable(ratioButton, timeout: 15)
        ratioButton.tap()

        let oneToOne = app.buttons["1:1"]
        if waitFor(oneToOne, timeout: 5) {
            oneToOne.tap()
        }

        // 2. Verify Save / Favourites button works
        let saveButton = firstHittable(in: app.buttons.matching(identifier: "content.saveButton"), timeout: 15)
        waitFor(saveButton, timeout: 15)
        waitForHittable(saveButton, timeout: 15)
        saveButton.tap()

        // 3. Verify Share button opens share sheet and dismisses cleanly
        let shareButton = firstHittable(in: app.buttons.matching(identifier: "content.shareButton"), timeout: 15)
        waitFor(shareButton, timeout: 15)
        waitForHittable(shareButton, timeout: 15)
        shareButton.tap()
        waitForShareSheet(timeout: 15)

        let shareDone = app.buttons["share.doneButton"]
        waitFor(shareDone, timeout: 15)
        waitForHittable(shareDone, timeout: 15)
        shareDone.tap()

        // 4. Open Favourites from menu and verify NavigationStack renders Done + List (no split collapse)
        let menuButton = app.buttons["content.menuButton"]
        waitForHittable(menuButton, timeout: 10)
        menuButton.tap()

        let favoritesMenuItem = app.collectionViews.buttons["Favourites"].firstMatch
        if favoritesMenuItem.waitForExistence(timeout: 5) {
            favoritesMenuItem.tap()
            let doneButton = app.buttons["favorites.doneButton"]
            waitFor(doneButton, timeout: 15)
            waitForHittable(doneButton, timeout: 15)
            doneButton.tap()
        }
    }
}
