import XCTest

@MainActor
final class SiteCapture: XCTestCase {
    let app = XCUIApplication()
    var tablet: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    func open() {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCUIDevice.shared.orientation = tablet ? .landscapeLeft : .portrait
        XCTAssertTrue(app.buttons["home-shelf-0"].waitForExistence(timeout: 50))
    }
    func snap(_ name: String) {
        Thread.sleep(forTimeInterval: 1.4)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = (tablet ? "pad-" : "phone-") + name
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
        XCTAssertTrue(button.waitForExistence(timeout: 15), id)
        button.tap()
    }
    func testLibrary() {
        open()
        if tablet { snap("shelf") }
        tab("音乐库")
        let tracks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'local-track-'"))
        XCTAssertTrue(tracks.element(boundBy: 5).waitForExistence(timeout: 25))
        snap("library")
        XCTAssertEqual(tracks.count, 6)
        XCTAssertTrue(app.buttons["local-track-Trouble I'm In"].exists)
        tap("local-track-Trouble I'm In")
        Thread.sleep(forTimeInterval: 2)
        if !tablet { tab("首页"); snap("playing-shelf") }
        tap(tablet ? "tablet-mini-lyrics" : "mini-player-open")
        let slider = app.sliders["player-progress"]
        XCTAssertTrue(slider.waitForExistence(timeout: 12))
        slider.adjust(toNormalizedSliderPosition: 0.37)
        snap("player")
        if !tablet { tap("player-page-lyrics") }
        snap("lyrics")
        let lines = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'player-lyric-line-'"))
        XCTAssertTrue(lines.firstMatch.waitForExistence(timeout: 10))
        tap(tablet ? "tablet-page-queue" : "player-page-queue")
        snap("queue")
    }
    func testStarboy() {
        open()
        tab("音乐库")
        tap("local-track-Die For You")
        tap(tablet ? "tablet-mini-lyrics" : "mini-player-open")
        let slider = app.sliders["player-progress"]
        XCTAssertTrue(slider.waitForExistence(timeout: 12))
        slider.adjust(toNormalizedSliderPosition: 0.32)
        snap("starboy")
        if !tablet { tap("player-page-lyrics") }
        snap("starboy-lyrics")
        tap("player-page-queue")
        snap("starboy-queue")
    }
    func testPrivacy() {
        if tablet { return }
        open()
        tab("设置")
        if !app.buttons["settings-about"].isHittable { app.swipeUp() }
        tap("settings-about")
        snap("about")
        for id in ["about-chat", "about-email", "about-feedback"] {
            XCTAssertTrue(app.descendants(matching: .any)[id].firstMatch.waitForExistence(timeout: 5), id)
        }
        XCTAssertFalse(app.buttons["鱼饼 GitHub 仓库"].exists)
        tap("about-privacy")
        snap("privacy")
        XCTAssertTrue(app.staticTexts["曲库与播放记录"].waitForExistence(timeout: 5))
    }
}
