import XCTest

final class PlaybackUITests: XCTestCase {
    @MainActor
    func testLocalPlaybackLyricsQueueAndRestoration() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-yubing-ui-fixture",
            "-yubing-ui-fixture-reset",
            "-AppleLanguages",
            "(en)",
        ]
        app.launch()

        let localMusicAction = app.buttons["home-action-localMusic"]
        XCTAssertTrue(localMusicAction.waitForExistence(timeout: 20))
        localMusicAction.tap()

        let amber = app.buttons["local-track-Amber"]
        XCTAssertTrue(amber.waitForExistence(timeout: 12))
        amber.tap()

        let miniPlayer = app.buttons["mini-player-open"]
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 12))
        XCTAssertTrue(miniPlayer.label.contains("Amber"))
        miniPlayer.tap()

        let progress = app.sliders["player-progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 10))
        let playbackStarted = expectation(
            for: NSPredicate { element, _ in
                guard let element = element as? XCUIElement else { return false }
                return Self.playedSeconds(from: element.value as? String ?? "") > 0
            },
            evaluatedWith: progress
        )
        wait(for: [playbackStarted], timeout: 10)

        let favorite = app.buttons["player-favorite"]
        XCTAssertTrue(favorite.waitForExistence(timeout: 8))
        favorite.tap()

        let lyricsPage = app.buttons["player-page-lyrics"]
        XCTAssertTrue(lyricsPage.waitForExistence(timeout: 8))
        lyricsPage.tap()
        let secondLine = app.buttons["player-lyric-line-1"]
        XCTAssertTrue(secondLine.waitForExistence(timeout: 10))
        secondLine.tap()

        let seekCompleted = expectation(
            for: NSPredicate { element, _ in
                guard let element = element as? XCUIElement else { return false }
                return Self.playedSeconds(from: element.value as? String ?? "") >= 12
            },
            evaluatedWith: progress
        )
        wait(for: [seekCompleted], timeout: 10)

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "iOS 18 local lyrics and seeking"
        attachment.lifetime = .keepAlways
        add(attachment)

        let queuePage = app.buttons["player-page-queue"]
        XCTAssertTrue(queuePage.waitForExistence(timeout: 8))
        queuePage.tap()
        let blue = app.buttons["queued-Blue"]
        XCTAssertTrue(blue.waitForExistence(timeout: 10))
        blue.tap()
        XCTAssertTrue(app.staticTexts["Blue"].waitForExistence(timeout: 10))

        let toggle = app.buttons["player-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        toggle.tap()
        let collapse = app.buttons["player-close"]
        XCTAssertTrue(collapse.waitForExistence(timeout: 8))
        collapse.tap()
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 8))
        XCTAssertTrue(miniPlayer.label.contains("Blue"))

        app.terminate()
        app.launchArguments = ["-yubing-ui-fixture", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 15))
        XCTAssertTrue(miniPlayer.label.contains("Blue"))
        miniPlayer.tap()

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(lyricsPage.waitForExistence(timeout: 10))
        lyricsPage.tap()
        XCTAssertTrue(secondLine.waitForExistence(timeout: 10))
        let landscapeAttachment = XCTAttachment(screenshot: app.screenshot())
        landscapeAttachment.name = "iOS 18 landscape lyrics"
        landscapeAttachment.lifetime = .keepAlways
        add(landscapeAttachment)
        XCUIDevice.shared.orientation = .portrait
    }

    private static func playedSeconds(from value: String) -> Int {
        guard let range = value.range(
            of: #"^\d+:\d+"#,
            options: .regularExpression
        ) else {
            return 0
        }
        let components = value[range].split(separator: ":")
        guard components.count == 2,
              let minutes = Int(components[0]),
              let seconds = Int(components[1]) else {
            return 0
        }
        return minutes * 60 + seconds
    }
}
