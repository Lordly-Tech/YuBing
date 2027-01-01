import XCTest
@MainActor final class WatchScreens: XCTestCase {
    let app = XCUIApplication()
    func testOffline() {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let menu = app.buttons["watch-menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap(); Thread.sleep(forTimeInterval: 0.9)
        let library = app.descendants(matching: .any)["watch-library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 5))
        library.tap(); Thread.sleep(forTimeInterval: 0.9)
        let track = app.buttons["watch-song-15"].firstMatch
        if !track.isHittable { app.swipeUp() }
        XCTAssertTrue(track.waitForExistence(timeout: 10))
        track.tap(); Thread.sleep(forTimeInterval: 0.9)
        let pause = app.buttons["暂停"].firstMatch
        XCTAssertTrue(pause.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["watch-title-15"].exists)
        pause.tap(); Thread.sleep(forTimeInterval: 0.9)
        let play = app.buttons["播放"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        play.tap(); XCTAssertTrue(pause.waitForExistence(timeout: 5))
        app.swipeLeft(); Thread.sleep(forTimeInterval: 0.9)
        let line = app.buttons["watch-lyric-2"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 6))
        if !line.isHittable { app.swipeUp() }
        line.tap()
        XCTAssertTrue(line.wait(for: \.isSelected, toEqual: true, timeout: 3))
        app.swipeRight(); Thread.sleep(forTimeInterval: 0.9); app.swipeRight(); Thread.sleep(forTimeInterval: 0.9)
        XCTAssertTrue(app.buttons["watch-queue-15"].firstMatch.waitForExistence(timeout: 5))
        app.swipeLeft(); Thread.sleep(forTimeInterval: 0.9)
        app.buttons["下一首"].firstMatch.tap(); Thread.sleep(forTimeInterval: 0.9)
        XCTAssertTrue(app.staticTexts["watch-title-10"].waitForExistence(timeout: 5))
        app.swipeLeft(); Thread.sleep(forTimeInterval: 0.9); app.swipeRight()
        app.terminate(); app.launch(); Thread.sleep(forTimeInterval: 0.9)
        XCTAssertTrue(app.staticTexts["watch-title-10"].waitForExistence(timeout: 8))
        menu.tap()
        let timer = app.descendants(matching: .any)["watch-timer"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 5))
        for _ in 0..<6 {
            if timer.exists && timer.isHittable { break }
            print(app.buttons.allElementsBoundByIndex.map { $0.label })
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.47))
            from.press(forDuration: 0.08, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.25)
            Thread.sleep(forTimeInterval: 0.6)
        }
        if !timer.exists { print(app.buttons.allElementsBoundByIndex.map { $0.identifier }) }
        XCTAssertTrue(timer.waitForExistence(timeout: 5))
        timer.tap()
        let preset = app.buttons["15 分钟后"].firstMatch
        XCTAssertTrue(preset.waitForExistence(timeout: 5))
        preset.tap()
        XCTAssertTrue(timer.waitForExistence(timeout: 5))
        timer.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "剩余时间")).firstMatch.waitForExistence(timeout: 5))
    }
}
