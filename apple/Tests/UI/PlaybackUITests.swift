import XCTest

final class PlaybackUITests: XCTestCase {
    @MainActor func testPlayLyricsSeekQueueAndRestore() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-yubing-ui-fixture", "-yubing-ui-fixture-reset", "-AppleLanguages", "(en)"]
        app.launch()

        let song = app.buttons["track-Amber"]
        XCTAssertTrue(song.waitForExistence(timeout: 20))
        song.tap()
        let mini = app.buttons["mini-open"]
        XCTAssertTrue(mini.waitForExistence(timeout: 8))
        mini.tap()
        let lyricsPage = app.buttons["player-page-lyrics"]
        XCTAssertTrue(lyricsPage.waitForExistence(timeout: 8))
        let progress = app.sliders["player-progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 8))
        let moving = NSPredicate { _, _ in
            let value = progress.value as? String
            return value != nil && value != "0:00" && progress.isEnabled
        }
        expectation(for: moving, evaluatedWith: progress)
        waitForExpectations(timeout: 10)
        app.buttons["player-favorite"].tap()
        lyricsPage.tap()
        let line = app.buttons["lyric-Amber second line"]
        XCTAssertTrue(line.waitForExistence(timeout: 8))
        line.tap()
        let seek = NSPredicate { _, _ in
            if let value = progress.value as? String, let seconds = Int(value.split(separator: ":").last ?? "") {
                return seconds >= 12 && seconds <= 19
            }
            return false
        }
        expectation(for: seek, evaluatedWith: progress)
        waitForExpectations(timeout: 8)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "iOS 18 synchronized lyrics"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.buttons["player-page-queue"].tap()
        let upcoming = app.buttons["queued-Blue"]
        XCTAssertTrue(upcoming.waitForExistence(timeout: 8))
        upcoming.tap()
        XCTAssertTrue(app.staticTexts["Blue"].waitForExistence(timeout: 8))
        app.buttons["player-toggle"].tap()
        app.buttons["player-close"].tap()
        XCTAssertTrue(mini.waitForExistence(timeout: 8))
        XCTAssertEqual(mini.value as? String, "Blue")

        app.terminate()
        app.launchArguments = ["-yubing-ui-fixture", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(mini.waitForExistence(timeout: 12))
        XCTAssertEqual(mini.value as? String, "Blue")
        mini.tap()
        XCTAssertTrue(app.buttons["player-close"].waitForExistence(timeout: 8))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["player-page-lyrics"].waitForExistence(timeout: 8))
        XCUIDevice.shared.orientation = .portrait
    }
}
