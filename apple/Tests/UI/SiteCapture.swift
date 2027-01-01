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
    func testAShelf() {
        open()
        snap("shelf")
        XCUIDevice.shared.orientation = tablet ? .portrait : .landscapeLeft
        snap("shelf-rotated")
        XCUIDevice.shared.orientation = tablet ? .landscapeLeft : .portrait
        tap("home-shelf-0")
        snap("album")
        let track = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'collection-track-'" )).firstMatch
        if !track.isHittable { app.swipeUp(); snap("album-tracks") }
        if track.isHittable { track.swipeLeft(); snap("album-edit-action") }
    }
    func testBrowse() {
        open("搜索")
        snap("discover")
        for name in ["albums", "artists"] {
            let choice = app.buttons["search-category-" + name].firstMatch
            if !choice.isHittable { app.swipeUp() }
            tap("search-category-" + name)
            snap(name)
            if name == "artists" {
                let artist = app.staticTexts["The Weeknd"].firstMatch
                if artist.isHittable { artist.tap(); snap("artist") }
            } else { app.navigationBars.buttons.element(boundBy: 0).tap() }
        }
    }
    func testCurrent() {
        open("音乐库")
        XCTAssertTrue(app.buttons["local-track-Die For You"].waitForExistence(timeout: 20))
        snap("library")
        for name in ["Trouble I'm In", "Fallin' Out", "Die For You"] {
            let song = app.buttons["local-track-" + name].firstMatch
            if song.isHittable { song.tap(); Thread.sleep(forTimeInterval: 2) }
        }
        snap("playing-library")
        tab("首页"); snap("playing-shelf")
        tap(tablet ? "tablet-mini-lyrics" : "mini-player-open")
        let slider = app.sliders["player-progress"]
        XCTAssertTrue(slider.waitForExistence(timeout: 12))
        slider.adjust(toNormalizedSliderPosition: 0.32)
        snap("player")
        tap(tablet ? "tablet-page-queue" : "player-page-queue")
        snap("queue")
        tap(tablet ? "tablet-page-lyrics" : "player-page-lyrics")
        snap("lyrics")
        XCUIDevice.shared.orientation = tablet ? .portrait : .landscapeLeft
        snap("player-rotated")
    }
    func playback() {
        open("音乐库")
        let song = app.buttons["local-track-Die For You"].firstMatch
        if !(app.buttons[tablet ? "tablet-mini-lyrics" : "mini-player-open"].waitForExistence(timeout: 3)) { song.tap() }
        tap(tablet ? "tablet-mini-lyrics" : "mini-player-open")
        tap("player-more")
    }
    func testDetails() {
        playback(); snap("actions")
        if app.buttons["收藏"].isHittable { tap("收藏"); tap("player-more") }
        tap("调整歌词时间"); snap("timing")
    }
    func testEditor() {
        open("音乐库")
        app.buttons["local-track-Die For You"].firstMatch.swipeLeft()
        snap("edit-action")
        tap("library-edit"); snap("editor")
    }
    func testFilter() {
        open("音乐库"); tap("library-source-filter"); snap("filter")
    }
    func testGroups() {
        open("搜索")
        for name in ["playlists", "songs", "history"] {
            let entry = app.buttons["search-category-" + name].firstMatch
            if !entry.isHittable { app.swipeUp() }
            tap("search-category-" + name); snap(name)
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
    }
    func testLookup() {
        open("搜索"); snap("recent")
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 5) { field.tap(); field.typeText("Die"); snap("search"); field.typeText("\n"); snap("results") }
    }
    func testSelection() {
        open("音乐库"); tap("library-select"); tap("batch-all"); snap("batch")
    }
    func testTimer() {
        playback(); tap("定时关闭"); snap("timer")
    }
    func testWatch() {
        open("音乐库")
        app.buttons["local-track-Die For You"].firstMatch.swipeRight()
        snap("watch-action")
    }
}
