import XCTest
@MainActor final class WatchScreens: XCTestCase {
    let app = XCUIApplication()
    func testOffline() {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let menu = app.buttons["watch-menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10), app.debugDescription)
        menu.tap(); Thread.sleep(forTimeInterval: 0.9)
        let library = app.descendants(matching: .any)["watch-library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 5), app.debugDescription)
        library.tap(); Thread.sleep(forTimeInterval: 0.9)
        let track = app.buttons["watch-song-15"].firstMatch
        if !track.isHittable { app.swipeUp() }
        XCTAssertTrue(track.waitForExistence(timeout: 10), app.debugDescription)
        track.tap(); Thread.sleep(forTimeInterval: 0.9)
        let pause = app.buttons["暂停"].firstMatch
        XCTAssertTrue(pause.waitForExistence(timeout: 10), app.debugDescription)
        Thread.sleep(forTimeInterval: 0.9); pause.tap(); Thread.sleep(forTimeInterval: 0.9)
        let play = app.buttons["播放"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        play.tap(); XCTAssertTrue(pause.waitForExistence(timeout: 5))
        app.swipeLeft(); Thread.sleep(forTimeInterval: 0.9)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.76)).tap()
        Thread.sleep(forTimeInterval: 0.9); XCTAssertTrue(app.staticTexts.count > 1, app.debugDescription)
        app.swipeRight(); Thread.sleep(forTimeInterval: 0.9); app.swipeRight(); Thread.sleep(forTimeInterval: 0.9)
        app.swipeLeft(); Thread.sleep(forTimeInterval: 0.9)
        app.buttons["下一首"].firstMatch.tap(); Thread.sleep(forTimeInterval: 0.9)
        XCTAssertTrue(app.staticTexts["Fallin' Out"].waitForExistence(timeout: 5), app.debugDescription)
        app.swipeLeft(); Thread.sleep(forTimeInterval: 0.9); app.swipeRight()
        app.terminate(); app.launch(); Thread.sleep(forTimeInterval: 0.9)
        XCTAssertTrue(app.staticTexts["Fallin' Out"].waitForExistence(timeout: 8), app.debugDescription)
    }
}
