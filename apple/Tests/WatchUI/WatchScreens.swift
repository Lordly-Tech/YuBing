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
        let track = app.buttons["watch-song-15"]
        XCTAssertTrue(track.waitForExistence(timeout: 12))
        snap("library")
        track.tap()
        let pause = app.buttons["暂停"]
        XCTAssertTrue(pause.waitForExistence(timeout: 10))
        snap("play")
        pause.tap()
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 4))
        let time = app.descendants(matching: .any)["watch-time"].firstMatch
        print("time before seek", time.value ?? "?")
        time.coordinate(withNormalizedOffset: CGVector(dx: 0.32, dy: 0.3)).tap()
        snap("seek")
        print("time after seek", time.value ?? "?")
        app.buttons["播放"].tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        snap("playing")
        app.swipeLeft(); snap("lyrics")
        app.swipeLeft(); snap("queue")
        app.swipeRight(); app.swipeRight(); snap("return")
        app.buttons["下一首"].tap()
        XCTAssertTrue(app.staticTexts["Fallin' Out"].waitForExistence(timeout: 5))
        snap("next")
        app.buttons["上一首"].tap()
        XCTAssertTrue(app.staticTexts["Die For You"].waitForExistence(timeout: 5))
        app.swipeRight(); snap("library-playing")
        app.terminate(); app.launch()
        XCTAssertTrue(track.waitForExistence(timeout: 10))
        track.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 10))
    }
}
