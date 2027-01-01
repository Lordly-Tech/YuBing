import XCTest
@MainActor final class WatchScreens: XCTestCase {
    let app = XCUIApplication()
    func snap(_ name: String) {
        Thread.sleep(forTimeInterval: 1.5)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "yb-" + name; shot.lifetime = .keepAlways; add(shot)
    }
    func testOffline() {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let menu = app.buttons["watch-menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10), app.debugDescription)
        menu.tap(); snap("menu")
        let library = app.descendants(matching: .any)["watch-library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 5), app.debugDescription)
        library.tap(); snap("library")
        let track = app.buttons["watch-song-15"].firstMatch
        if !track.isHittable { app.swipeUp() }
        XCTAssertTrue(track.waitForExistence(timeout: 10), app.debugDescription)
        track.tap(); snap("selection")
        let pause = app.buttons["暂停"].firstMatch
        XCTAssertTrue(pause.waitForExistence(timeout: 10), app.debugDescription)
        snap("playing"); pause.tap(); snap("pause")
        let play = app.buttons["播放"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        play.tap(); XCTAssertTrue(pause.waitForExistence(timeout: 5))
        app.swipeLeft(); snap("lyrics")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.76)).tap()
        snap("seek"); print(app.debugDescription)
        app.swipeRight(); snap("return"); app.swipeRight(); snap("queue")
        app.swipeLeft(); snap("back")
        app.buttons["下一首"].firstMatch.tap(); snap("next")
        XCTAssertTrue(app.staticTexts["Fallin' Out"].waitForExistence(timeout: 5), app.debugDescription)
        app.swipeLeft(); snap("translation"); app.swipeRight()
        app.terminate(); app.launch(); snap("restore")
        XCTAssertTrue(app.staticTexts["Fallin' Out"].waitForExistence(timeout: 8), app.debugDescription)
    }
}
