import XCTest

final class PlaybackUITests: XCTestCase {
    @MainActor
    func testChineseTabOrderAndSettingsHeader() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-yubing-ui-fixture", "-yubing-ui-fixture-reset", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.buttons["home-action-localMusic"].waitForExistence(timeout: 20))
        let tabs = app.tabBars.buttons.allElementsBoundByIndex.sorted { $0.frame.midX < $1.frame.midX }
        XCTAssertEqual(tabs.map(\.label), ["首页", "音乐库", "搜索", "设置"])
        capture(app, name: "Chinese home tabs")
        tabs[2].tap()
        XCTAssertTrue(app.buttons["search-category-localMusic"].waitForExistence(timeout: 10))
        tabs[3].tap()
        XCTAssertTrue(app.staticTexts["播放器"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["设置"].exists)
        XCTAssertTrue(app.buttons["settings-local-music"].exists)
        XCTAssertLessThan(
            app.buttons["settings-local-music"].frame.minY,
            app.staticTexts["播放器"].frame.minY
        )
        XCTAssertFalse(app.navigationBars.buttons["关闭"].exists)
        XCTAssertFalse(app.navigationBars.staticTexts["鱼饼"].exists)
        capture(app, name: "Chinese settings header")
    }

    @MainActor
    func testRemovePlayingSongsAndRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-yubing-ui-fixture", "-yubing-ui-fixture-reset", "-AppleLanguages", "(en)"]
        app.launch()
        let local = app.buttons["home-action-localMusic"]
        XCTAssertTrue(local.waitForExistence(timeout: 20))
        local.tap()
        let amber = app.buttons["local-track-Amber"]
        let blue = app.buttons["local-track-Blue"]
        let mini = app.buttons["mini-player-open"]
        XCTAssertTrue(amber.waitForExistence(timeout: 12))
        amber.tap()
        XCTAssertTrue(mini.wait(for: \.label, toEqual: "Amber", timeout: 10))
        for track in [amber, blue] {
            track.press(forDuration: 1)
            let action = app.buttons["Remove from Local Music"]
            XCTAssertTrue(action.waitForExistence(timeout: 8))
            action.tap()
            let confirmation = app.sheets.buttons["Remove from Local Music"]
            XCTAssertTrue(confirmation.waitForExistence(timeout: 8))
            confirmation.tap()
            XCTAssertTrue(track.waitForNonExistence(timeout: 10))
            if track === amber {
                XCTAssertTrue(mini.wait(for: \.label, toEqual: "Blue", timeout: 10))
            }
        }
        XCTAssertTrue(mini.waitForNonExistence(timeout: 10))
        app.terminate()
        app.launchArguments = ["-yubing-ui-fixture", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(local.waitForExistence(timeout: 20))
        local.tap()
        XCTAssertTrue(app.buttons["Import Audio Files"].waitForExistence(timeout: 10))
        XCTAssertFalse(amber.exists || blue.exists || mini.exists)
    }

    @MainActor
    func testHomeAndSearchDiscovery() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-yubing-ui-fixture", "-yubing-ui-fixture-reset", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Recently Added"].waitForExistence(timeout: 20))
        capture(app, name: "Local music home")
        let recentAmber = app.buttons.matching(
            NSPredicate(
                format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
                "home-recently-added-song-",
                "Amber"
            )
        ).firstMatch
        XCTAssertTrue(recentAmber.waitForExistence(timeout: 10))
        recentAmber.tap()
        XCTAssertTrue(app.staticTexts["Fixture Album"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["mini-player-open"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        capture(app, name: "Recently added album")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabBars.buttons["Search"].tap()
        let category = app.buttons["search-category-localMusic"]
        XCTAssertTrue(category.waitForExistence(timeout: 10))
        capture(app, name: "Local discovery")
        category.tap()
        XCTAssertTrue(app.buttons["local-track-Amber"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["library-quick-import"].exists)
        XCTAssertTrue(app.buttons["library-quick-scan"].exists)
        XCTAssertTrue(app.buttons["library-quick-wifi"].exists)
        XCTAssertTrue(app.buttons["library-quick-watch"].exists)
        XCTAssertTrue(app.buttons["library-quick-shuffle"].exists)
        capture(app, name: "Local library")
        app.buttons["local-track-Amber"].tap()
        let miniPlayer = app.buttons["mini-player-open"]
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["search-category-albums"].waitForExistence(timeout: 10))
        app.buttons["search-category-albums"].tap()
        XCTAssertTrue(app.buttons["library-quick-import"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Fixture Album"].waitForExistence(timeout: 10))
        app.staticTexts["Fixture Album"].tap()
        XCTAssertTrue(app.navigationBars["Fixture Album"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        XCTAssertFalse(app.buttons["mini-player-open"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10))
    }

    @MainActor
    func testDarkHomeTabBarRemainsStyledAcrossScrollChanges() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-yubing-ui-fixture",
            "-yubing-ui-fixture-reset",
            "-AppleInterfaceStyle",
            "Dark",
            "-AppleLanguages",
            "(en)",
        ]
        app.launch()

        let homeTitle = app.navigationBars["Home"]
        XCTAssertTrue(homeTitle.waitForExistence(timeout: 20))
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10))
        capture(app, name: "Dark home top")

        let homeScrollView = app.scrollViews["home-scroll-view"]
        XCTAssertTrue(homeScrollView.waitForExistence(timeout: 10))
        homeScrollView.swipeUp()
        XCTAssertTrue(tabBar.exists)
        capture(app, name: "Dark home scrolled")
        homeScrollView.swipeDown()
        XCTAssertTrue(homeTitle.waitForExistence(timeout: 10))
        XCTAssertTrue(tabBar.exists)
        capture(app, name: "Dark home returned to top")
    }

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
        let artist = app.staticTexts["Fixture Artist"]
        if artist.waitForExistence(timeout: 5) {
            XCTAssertLessThanOrEqual(artist.frame.maxY, progress.frame.minY)
        }
        let playbackStarted = expectation(
            for: NSPredicate { element, _ in
                guard let element = element as? XCUIElement else { return false }
                return Self.playedSeconds(from: element.value as? String ?? "") > 0
            },
            evaluatedWith: progress
        )
        wait(for: [playbackStarted], timeout: 10)

        capture(app, name: "Portrait artwork")
        let toggle = app.buttons["player-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        toggle.tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Play", timeout: 8))

        // MeloX keeps the portrait favorite action inside the More menu.
        let more = app.buttons["player-more"]
        XCTAssertTrue(more.waitForExistence(timeout: 8))
        more.tap()
        let favorite = app.buttons["Favorite"]
        XCTAssertTrue(favorite.waitForExistence(timeout: 8))
        favorite.tap()
        more.tap()
        XCTAssertTrue(app.buttons["Unfavorite"].waitForExistence(timeout: 8))
        app.buttons["Adjust Lyrics Timing"].tap()
        let offset = app.staticTexts["timing-offset"]
        XCTAssertTrue(offset.waitForExistence(timeout: 8))
        app.buttons["timing-earlier"].tap()
        XCTAssertTrue(offset.wait(for: \.label, toEqual: "+0.1 s", timeout: 5))
        capture(app, name: "Track timing adjustment")
        app.buttons["timing-later"].tap()
        XCTAssertTrue(offset.wait(for: \.label, toEqual: "+0.0 s", timeout: 5))
        app.buttons["timing-earlier"].tap()
        app.buttons["timing-reset"].tap()
        XCTAssertTrue(offset.wait(for: \.label, toEqual: "+0.0 s", timeout: 5))
        app.buttons["Done"].tap()

        let lyricsPage = app.buttons["player-page-lyrics"]
        XCTAssertTrue(lyricsPage.waitForExistence(timeout: 8))
        lyricsPage.tap()
        let secondLine = app.buttons["player-lyric-line-1"]
        XCTAssertTrue(secondLine.waitForExistence(timeout: 10))
        secondLine.tap()

        let seekCompleted = expectation(
            for: NSPredicate { element, _ in
                guard let element = element as? XCUIElement else { return false }
                return Self.playedSeconds(from: element.value as? String ?? "") == 12
            },
            evaluatedWith: progress
        )
        wait(for: [seekCompleted], timeout: 10)

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "iOS 18 local lyrics and seeking"
        attachment.lifetime = .keepAlways
        add(attachment)

        toggle.tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 8))
        let queuePage = app.buttons["player-page-queue"]
        XCTAssertTrue(queuePage.waitForExistence(timeout: 8))
        queuePage.tap()
        let blue = app.buttons["queued-Blue"]
        XCTAssertTrue(blue.waitForExistence(timeout: 10))
        capture(app, name: "Playback queue")
        blue.tap()
        XCTAssertTrue(miniPlayer.wait(for: \.label, toEqual: "Blue", timeout: 10))
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 10))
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
        defer { XCUIDevice.shared.orientation = .portrait }
        let rotated = expectation(for: NSPredicate { element, _ in
            guard let window = element as? XCUIElement else { return false }
            return window.frame.width > window.frame.height
        }, evaluatedWith: app)
        wait(for: [rotated], timeout: 10)
        XCTAssertTrue(lyricsPage.waitForExistence(timeout: 10))
        lyricsPage.tap()
        XCTAssertTrue(secondLine.waitForExistence(timeout: 10))
        let midpoint = app.frame.midX
        let rightPanel = expectation(for: NSPredicate { element, _ in
            guard let line = element as? XCUIElement else { return false }
            return line.isHittable && line.frame.midX > midpoint
        }, evaluatedWith: secondLine)
        wait(for: [rightPanel], timeout: 10)
        secondLine.tap()
        capture(app, name: "iOS 18 landscape lyrics")
        // Landscape keeps the progress control on the artwork page only.
        XCTAssertTrue(lyricsPage.waitForExistence(timeout: 8))
        lyricsPage.tap()
        XCTAssertTrue(progress.waitForExistence(timeout: 8))
        let landscapeSeek = expectation(for: NSPredicate { element, _ in
            guard let slider = element as? XCUIElement else { return false }
            return Self.playedSeconds(from: slider.value as? String ?? "") == 12
        }, evaluatedWith: progress)
        wait(for: [landscapeSeek], timeout: 10)
        capture(app, name: "Landscape playback controls")
    }

    @MainActor
    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    fileprivate static func playedSeconds(from value: String) -> Int {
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

final class TabletPlaybackUITests: XCTestCase {
    @MainActor
    func testSplitPlayerLyricsAndQueue() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-yubing-ui-fixture", "-yubing-ui-fixture-reset", "-AppleLanguages", "(en)"]
        app.launch()
        let local = app.buttons["home-action-localMusic"]
        XCTAssertTrue(local.waitForExistence(timeout: 20))
        local.tap()
        let amber = app.buttons["local-track-Amber"]
        XCTAssertTrue(amber.waitForExistence(timeout: 12))
        amber.tap()
        let expand = app.buttons["tablet-mini-lyrics"]
        XCTAssertTrue(expand.waitForExistence(timeout: 12))
        expand.tap()
        let collapse = app.buttons["tablet-player-collapse"]
        XCTAssertTrue(collapse.waitForExistence(timeout: 10))
        let toggle = app.buttons["player-toggle"]
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 10))
        toggle.tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Play", timeout: 8))
        let progress = app.sliders["player-progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 8))
        let secondLine = app.buttons["player-lyric-line-1"]
        XCTAssertTrue(secondLine.waitForExistence(timeout: 10))
        XCTAssertTrue(secondLine.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertLessThan(progress.frame.midX, app.frame.midX)
        XCTAssertGreaterThan(secondLine.frame.midX, app.frame.midX)
        secondLine.tap()
        let seek = expectation(for: NSPredicate { element, _ in
            guard let slider = element as? XCUIElement else { return false }
            return PlaybackUITests.playedSeconds(from: slider.value as? String ?? "") == 12
        }, evaluatedWith: progress)
        wait(for: [seek], timeout: 10)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "iPad split lyrics and playback controls"
        attachment.lifetime = .keepAlways
        add(attachment)
        let queue = app.buttons["tablet-page-queue"]
        XCTAssertTrue(queue.waitForExistence(timeout: 8))
        queue.tap()
        let blue = app.buttons["queued-Blue"]
        XCTAssertTrue(blue.waitForExistence(timeout: 10))
        blue.tap()
        collapse.tap()
        let mini = app.buttons["tablet-mini-open"]
        XCTAssertTrue(mini.wait(for: \.label, toEqual: "Blue", timeout: 10))
    }
}
