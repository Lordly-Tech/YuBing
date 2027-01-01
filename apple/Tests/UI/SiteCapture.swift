import XCTest

@MainActor
final class SiteCapture: XCTestCase {
    let app = XCUIApplication()
    var tablet: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    func open(_ title: String? = nil) {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "-appleMusicLyricsInterfaceAutoHideDelay", "30"]
        app.launch()
        XCUIDevice.shared.orientation = tablet ? .landscapeLeft : .portrait
        XCTAssertTrue(app.buttons["home-shelf-0"].waitForExistence(timeout: 55))
        if let title { tab(title) }
    }
    func snap(_ name: String) {
        Thread.sleep(forTimeInterval: 1.6)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "yb-" + name
        shot.lifetime = .keepAlways
        add(shot)
    }
    func tab(_ title: String) {
        let entry = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND (elementType == %d OR elementType == %d)", title, XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.staticText.rawValue)).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
    }
    func tap(_ id: String) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 12), id)
        button.tap()
    }
    func testAPlayAndLike() {
        open("音乐库")
        tap("local-track-Die For You")
        tap("mini-player-open")
        tap("player-more")
        if app.buttons["收藏"].waitForExistence(timeout: 4) { tap("收藏") }
        Thread.sleep(forTimeInterval: 1.5)
    }
    func category(_ name: String) {
        open("搜索")
        let entry = app.buttons["search-category-" + name].firstMatch
        if !entry.isHittable { app.swipeUp() }
        tap("search-category-" + name); snap(name)
    }
    func testArtists() {
        category("artists")
        let artist = app.staticTexts["The Weeknd"].firstMatch
        if !artist.isHittable { app.swipeUp() }
        if artist.isHittable { artist.tap(); snap("artist") }
    }
    func testFavorites() { category("songs") }
    func testHistory() { category("history") }
}
