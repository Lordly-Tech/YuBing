import XCTest

final class PlaybackUITests: XCTestCase {
    @MainActor
    func testServiceOverLimitStopsAndOffersPro() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-yubing-ui-fixture", "-yubing-ui-fixture-reset", "-yubing-ui-service",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.buttons["home-shelf-0"].waitForExistence(timeout: 25))
        app.tabBars.buttons["设置"].tap()
        for id in ["settings-services", "services-music", "nearby-webDAV", "service-connect"] {
            let button = app.buttons[id]
            XCTAssertTrue(button.waitForExistence(timeout: 10), id)
            button.tap()
        }
        let notice = app.alerts["超出免费导入上限"]
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        let detail = notice.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "还可添加 8 首", "本次未导入")).firstMatch
        XCTAssertTrue(detail.exists)
        capture(app, name: "Service import limit")
        notice.buttons["取消"].tap()
        XCTAssertTrue(app.buttons["service-connect"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(app.staticTexts["正在读取曲库…"].exists)
        app.buttons["service-connect"].tap()
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        notice.buttons["解锁鱼饼 Pro"].tap()
        XCTAssertTrue(app.navigationBars["鱼饼 Pro"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "已导入 2 首")).firstMatch.exists)
    }

    @MainActor
    func testPrivacyPolicyFromAbout() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-yubing-ui-fixture", "-yubing-ui-fixture-reset",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let settings = app.tabBars.buttons["设置"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        let about = app.buttons["settings-about"]
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 10))
        if !about.isHittable { app.swipeUp() }
        XCTAssertTrue(about.waitForExistence(timeout: 10))
        about.tap()
        let policy = app.buttons["about-privacy"]
        XCTAssertTrue(policy.waitForExistence(timeout: 10))
        for id in ["about-chat", "about-email", "about-feedback"] {
            XCTAssertTrue(app.descendants(matching: .any)[id].firstMatch.waitForExistence(timeout: 5), id)
        }
        XCTAssertTrue(app.descendants(matching: .any)["about-email"].firstMatch.label.contains("联系我们"))
        XCTAssertFalse(app.buttons["鱼饼 GitHub 仓库"].exists)
        policy.tap()
        XCTAssertTrue(app.navigationBars["隐私政策"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["曲库与播放记录"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["about-email"].firstMatch.exists)
        app.navigationBars["隐私政策"].buttons.firstMatch.tap()
        XCTAssertTrue(policy.waitForExistence(timeout: 5))
        let copyright = app.staticTexts["© 2027 Lordly Tech · 鱼饼本体版权所有"]
        for _ in 0..<6 {
            if copyright.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(copyright.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["免责声明"].exists)
    }

    @MainActor
    func testChineseTabOrderAndSettingsHeader() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-yubing-ui-fixture", "-yubing-ui-fixture-reset", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.buttons["home-shelf-0"].waitForExistence(timeout: 20))
        let tabs = app.tabBars.buttons.allElementsBoundByIndex.sorted { $0.frame.midX < $1.frame.midX }
        XCTAssertEqual(tabs.map(\.label), ["首页", "音乐库", "搜索", "设置"])
        capture(app, name: "Chinese home tabs")
        tabs[2].tap()
        XCTAssertTrue(app.buttons["search-category-localMusic"].waitForExistence(timeout: 10))
        tabs[3].tap()
        XCTAssertTrue(app.staticTexts["播放器"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["设置"].exists)
        XCTAssertTrue(app.buttons["settings-services"].exists)
        XCTAssertLessThan(
            app.buttons["settings-services"].frame.minY,
            app.staticTexts["播放器"].frame.minY
        )
        XCTAssertFalse(app.navigationBars.buttons["关闭"].exists)
        XCTAssertFalse(app.navigationBars.staticTexts["鱼饼"].exists)
        capture(app, name: "Chinese settings header")
        app.buttons["settings-services"].tap()
        XCTAssertTrue(app.buttons["services-transfer"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["services-music"].isEnabled)
        capture(app, name: "Chinese services")
        app.buttons["services-transfer"].tap()
        for id in ["import", "watch", "wifi", "history"] {
            XCTAssertTrue(app.buttons["transfer-" + id].waitForExistence(timeout: 8))
        }
        capture(app, name: "Chinese transfer options")
        app.buttons["transfer-history"].tap()
        XCTAssertTrue(app.navigationBars["传输进度及历史"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testRemovePlayingSongsAndRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-yubing-ui-fixture", "-yubing-ui-fixture-reset", "-AppleLanguages", "(en)"]
        app.launch()
        let local = app.tabBars.buttons["Library"]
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
    func testHomeFollowsPlayingAlbumAndAdjustsPlayback() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-yubing-ui-fixture", "-yubing-ui-fixture-reset", "-yubing-ui-covers",
                               "-yubing-ui-long-track", "-yubing-ui-inline-controls", "-AppleLanguages", "(en)"]
        app.launch()
        let shelf = app.buttons["home-shelf-0"]
        let progress = app.sliders["home-progress"]
        let volume = app.sliders["home-volume"]
        let toggle = app.buttons["home-toggle"]
        let home = app.tabBars.buttons["Home"]
        let library = app.tabBars.buttons["Library"]
        XCTAssertTrue(shelf.waitForExistence(timeout: 30))
        XCTAssertFalse(shelf.label.contains("Fixture Album"))
        XCTAssertFalse(progress.exists || volume.exists || toggle.exists)
        library.tap()
        let amber = app.buttons["local-track-Amber"]
        XCTAssertTrue(amber.waitForExistence(timeout: 10))
        capture(app, name: "Library audio quality")
        for (title, badge) in [("Blue", "WAV, HR"), ("Breeze", "M4A, HQ"), ("Cloud", "WAV, SQ")] {
            let track = app.buttons["local-track-\(title)"]
            XCTAssertTrue(track.waitForExistence(timeout: 8))
            XCTAssertTrue(track.label.contains(badge), track.label)
        }
        amber.tap()
        let mini = app.buttons["mini-player-open"]
        XCTAssertTrue(mini.waitForExistence(timeout: 12))
        home.tap()
        XCTAssertTrue(progress.wait(for: \.isHittable, toEqual: true, timeout: 15))
        XCTAssertTrue(volume.isHittable)
        XCTAssertFalse(mini.exists)
        XCTAssertTrue(shelf.label.contains("Fixture Album"))
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 10))
        XCTAssertLessThan(progress.frame.midY, toggle.frame.midY)
        XCTAssertLessThan(toggle.frame.midY, volume.frame.midY)
        toggle.tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Play", timeout: 8))
        toggle.tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 8))
        progress.adjust(toNormalizedSliderPosition: 0.5)
        let seek = expectation(for: NSPredicate { element, _ in
            guard let slider = element as? XCUIElement else { return false }
            return (70...120).contains(Self.playedSeconds(from: slider.value as? String ?? ""))
        }, evaluatedWith: progress)
        wait(for: [seek], timeout: 10)
        let previousVolume = volume.normalizedSliderPosition
        volume.adjust(toNormalizedSliderPosition: 0.35)
        XCTAssertLessThan(volume.normalizedSliderPosition, previousVolume)
        XCTAssertTrue(shelf.label.contains("Fixture Album"))
        capture(app, name: "Home inline controls portrait")
        shelf.swipeLeft()
        XCTAssertTrue(progress.waitForNonExistence(timeout: 8))
        XCTAssertFalse(toggle.exists)
        XCTAssertFalse(shelf.label.contains("Fixture Album"))
        library.tap()
        home.tap()
        XCTAssertTrue(progress.waitForExistence(timeout: 10))
        XCTAssertTrue(shelf.label.contains("Fixture Album"))
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let landscape = expectation(for: NSPredicate { element, _ in
            guard let window = element as? XCUIElement else { return false }
            return window.frame.width > window.frame.height
        }, evaluatedWith: app)
        wait(for: [landscape], timeout: 10)
        XCTAssertTrue(progress.isHittable && volume.isHittable)
        XCTAssertLessThan(progress.frame.maxX, volume.frame.minX)
        XCTAssertTrue(toggle.isHittable)
        XCTAssertGreaterThan(toggle.frame.midY, progress.frame.midY)
        toggle.tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Play", timeout: 8))
        capture(app, name: "Home inline controls landscape")
    }

    @MainActor
    func testCoverFlowSwipeBackRestoresTabsDuringPlayback() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-yubing-ui-fixture", "-yubing-ui-fixture-reset", "-AppleLanguages", "(en)"]
        app.launch()
        let library = app.tabBars.buttons["Library"]
        XCTAssertTrue(library.waitForExistence(timeout: 20))
        library.tap()
        let song = app.buttons["local-track-Amber"]
        XCTAssertTrue(song.waitForExistence(timeout: 10))
        song.tap()
        let mini = app.buttons["mini-player-open"]
        XCTAssertTrue(mini.waitForExistence(timeout: 10))
        app.tabBars.buttons["Home"].tap()
        let shelf = app.buttons["home-shelf-0"]
        for _ in 0..<2 {
            XCTAssertTrue(shelf.waitForExistence(timeout: 10))
            shelf.tap()
            let track = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'collection-track-'")).firstMatch
            XCTAssertTrue(track.waitForExistence(timeout: 10))
            XCTAssertTrue(library.waitForNonExistence(timeout: 5))
            XCTAssertTrue(mini.waitForNonExistence(timeout: 5))
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.002, dy: 0.45))
                .press(forDuration: 0.12, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.45)))
            XCTAssertTrue(library.wait(for: \.isHittable, toEqual: true, timeout: 10))
            if #available(iOS 26, *) {
                XCTAssertTrue(mini.waitForExistence(timeout: 5))
            } else {
                XCTAssertFalse(mini.exists)
            }
        }
        library.tap()
        XCTAssertTrue(mini.waitForExistence(timeout: 5))
    }

    @MainActor
    func testHomeAndSearchDiscovery() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-yubing-ui-fixture", "-yubing-ui-fixture-reset", "-AppleLanguages", "(en)"]
        app.launch()
        let shelf = app.buttons["home-shelf-0"]
        XCTAssertTrue(shelf.waitForExistence(timeout: 20))
        shelf.tap()
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'collection-track-'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["mini-player-open"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        if !first.isHittable { app.swipeUp() }
        first.swipeLeft()
        let edit = app.buttons["collection-edit"].firstMatch
        XCTAssertTrue(edit.wait(for: \.isHittable, toEqual: true, timeout: 8))
        capture(app, name: "Album edit swipe")
        edit.tap()
        XCTAssertTrue(app.buttons["metadata-save"].waitForExistence(timeout: 8))
        app.buttons["Cancel"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabBars.buttons["Search"].tap()
        let category = app.buttons["search-category-localMusic"]
        XCTAssertTrue(category.waitForExistence(timeout: 10))
        capture(app, name: "Local discovery")
        category.tap()
        XCTAssertTrue(app.buttons["local-track-Amber"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["library-quick-import"].exists)
        XCTAssertFalse(app.buttons["library-quick-scan"].exists)
        XCTAssertFalse(app.buttons["library-quick-wifi"].exists)
        XCTAssertFalse(app.buttons["library-quick-watch"].exists)
        XCTAssertFalse(app.buttons["library-quick-shuffle"].exists)
        capture(app, name: "Local library")
        app.buttons["local-track-Amber"].tap()
        let miniPlayer = app.buttons["mini-player-open"]
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["search-category-albums"].waitForExistence(timeout: 10))
        app.buttons["search-category-albums"].tap()
        XCTAssertTrue(app.staticTexts["Fixture Album"].waitForExistence(timeout: 10))
        app.staticTexts["Fixture Album"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        XCTAssertFalse(app.buttons["mini-player-open"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10))
    }

    @MainActor
    func testDarkCoverFlowAcrossRotation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-yubing-ui-fixture", "-yubing-ui-fixture-reset", "-yubing-ui-covers",
                               "-yubing-ui-dark", "-AppleLanguages", "(en)"]
        app.launch()
        let shelf = app.buttons["home-shelf-0"]
        XCTAssertTrue(shelf.waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["home-shelf-1"].exists)
        let initial = shelf.label
        capture(app, name: "Cover Flow portrait")
        shelf.swipeLeft()
        XCTAssertNotEqual(initial, shelf.label)
        let selected = shelf.label
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(shelf.waitForExistence(timeout: 8))
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertEqual(selected, shelf.label)
        XCTAssertTrue(app.tabBars.firstMatch.exists)
        capture(app, name: "Cover Flow landscape")
        XCUIDevice.shared.orientation = .portrait
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["settings-services"].waitForExistence(timeout: 10))
        capture(app, name: "Dark settings")
    }

    @MainActor
    func testLibrarySwipeAndBatchActions() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-yubing-ui-fixture", "-yubing-ui-fixture-reset", "-AppleLanguages", "(en)"]
        app.launch()
        let library = app.tabBars.buttons["Library"]
        XCTAssertTrue(library.waitForExistence(timeout: 20))
        library.tap()
        let amber = app.buttons["local-track-Amber"]
        XCTAssertTrue(amber.waitForExistence(timeout: 10))
        amber.swipeLeft()
        let edit = app.buttons["library-edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 6))
        edit.tap()
        let title = app.textFields["metadata-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Choose from Photos"].waitForExistence(timeout: 8))
        title.tap()
        title.typeText("Mix")
        capture(app, name: "Library editor")
        app.buttons["metadata-save"].tap()
        XCTAssertTrue(amber.waitForNonExistence(timeout: 8))
        let blue = app.buttons["local-track-Blue"]
        blue.swipeRight()
        app.buttons["library-watch"].tap()
        XCTAssertTrue(app.buttons["history-done"].waitForExistence(timeout: 8))
        capture(app, name: "Watch transfer without pairing")
        app.buttons["history-done"].tap()
        app.buttons["library-select"].tap()
        app.buttons["batch-all"].tap()
        XCTAssertTrue(app.buttons["batch-watch"].isEnabled)
        capture(app, name: "Library multiselect")
        app.buttons["batch-watch"].tap()
        XCTAssertTrue(app.buttons["history-done"].waitForExistence(timeout: 8))
        app.buttons["history-done"].tap()
        app.buttons["library-select"].tap()
        app.buttons["batch-all"].tap()
        app.buttons["batch-remove"].tap()
        app.sheets.buttons["Remove from Local Music"].tap()
        XCTAssertTrue(blue.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Import Audio Files"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testLocalPlaybackLyricsQueueAndRestoration() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-yubing-ui-fixture",
            "-yubing-ui-fixture-reset",
            "-yubing-ui-long-track",
            "-AppleLanguages",
            "(en)",
        ]
        app.launch()

        let localMusicAction = app.tabBars.buttons["Library"]
        XCTAssertTrue(localMusicAction.waitForExistence(timeout: 20))
        localMusicAction.tap()

        let amber = app.buttons["local-track-Amber"]
        XCTAssertTrue(amber.waitForExistence(timeout: 12))
        let libraryBadge = amber.label.contains("FLAC, HR") ? "FLAC, HR" : "FLAC, SQ"
        XCTAssertTrue(amber.label.contains(libraryBadge), amber.label)
        amber.tap()

        let miniPlayer = app.buttons["mini-player-open"]
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 12))
        XCTAssertTrue(miniPlayer.label.contains("Amber"))
        if #available(iOS 26, *) {
            app.tabBars.buttons["Home"].tap()
            let shelf = app.buttons["home-shelf-0"]
            XCTAssertTrue(shelf.waitForExistence(timeout: 10))
            XCTAssertTrue(shelf.label.contains("Fixture Album"))
            XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10))
            XCTAssertFalse(app.sliders["home-progress"].exists || app.sliders["home-volume"].exists)
            XCTAssertFalse(app.buttons["home-toggle"].exists)
            capture(app, name: "Home native mini player")
        }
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

        let toggle = app.buttons["player-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        toggle.tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Play", timeout: 8))
        capture(app, name: "Portrait artwork")
        let artist = app.staticTexts["player-artwork-artist"]
        XCTAssertTrue(artist.waitForExistence(timeout: 8))
        XCTAssertEqual(artist.label, "Fixture Artist")
        XCTAssertLessThanOrEqual(artist.frame.maxY, progress.frame.minY)
        let badge = app.descendants(matching: .any).matching(identifier: "player-audio-format").firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 8))
        XCTAssertTrue((badge.value as? String ?? "").contains(libraryBadge))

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
        attachment.name = "Local lyrics and seeking"
        attachment.lifetime = .keepAlways
        add(attachment)

        // Open the queue while paused so a slow runner cannot advance past the next track.
        let queuePage = app.buttons["player-page-queue"]
        if !queuePage.wait(for: \.isHittable, toEqual: true, timeout: 2) {
            secondLine.tap()
        }
        XCTAssertTrue(queuePage.wait(for: \.isHittable, toEqual: true, timeout: 8))
        queuePage.tap()
        let blue = app.buttons["queued-Blue"]
        XCTAssertTrue(blue.waitForExistence(timeout: 10))
        toggle.tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 8))
        capture(app, name: "Playback queue")
        blue.tap()
        // The mini player is behind the full-screen cover until it is dismissed.
        XCTAssertTrue(app.staticTexts["Blue"].waitForExistence(timeout: 10))
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 10))
        toggle.tap()
        let collapse = app.buttons["player-close"]
        XCTAssertTrue(collapse.waitForExistence(timeout: 8))
        collapse.tap()
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 8))
        XCTAssertTrue(miniPlayer.wait(for: \.label, toEqual: "Blue", timeout: 10))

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
        capture(app, name: "Landscape lyrics")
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
    func testTabletCoverFlowRotation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-yubing-ui-fixture", "-yubing-ui-fixture-reset", "-yubing-ui-covers", "-AppleLanguages", "(en)"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            let top = app.buttons["home-shelf-0"]
            let bottom = app.buttons["home-shelf-1"]
            XCTAssertTrue(top.waitForExistence(timeout: 30))
            XCTAssertTrue(bottom.waitForExistence(timeout: 10))
            XCTAssertLessThanOrEqual(top.frame.maxY, bottom.frame.minY + 1)
            XCTAssertNotEqual(top.label, bottom.label)
            XCTAssertEqual(app.frame.width > app.frame.height, orientation.isLandscape)
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = orientation.isLandscape ? "Tablet shelves landscape" : "Tablet shelves portrait"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    @MainActor
    func testSplitPlayerLyricsAndQueue() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-yubing-ui-fixture", "-yubing-ui-fixture-reset", "-AppleLanguages", "(en)"]
        app.launch()
        let local = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Library' AND (elementType == %d OR elementType == %d)", XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.staticText.rawValue)).firstMatch
        XCTAssertTrue(local.waitForExistence(timeout: 20))
        local.tap()
        let amber = app.buttons["local-track-Amber"]
        XCTAssertTrue(amber.waitForExistence(timeout: 12))
        amber.tap()
        let expand = app.buttons["tablet-mini-open"]
        XCTAssertTrue(expand.waitForExistence(timeout: 12))
        expand.tap()
        let collapse = app.buttons["tablet-player-collapse"]
        XCTAssertTrue(app.buttons["player-close"].waitForExistence(timeout: 10))
        XCTAssertFalse(collapse.exists)
        XCTAssertTrue(app.staticTexts["player-artwork-artist"].waitForExistence(timeout: 8))
        XCUIDevice.shared.orientation = .landscapeLeft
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
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.buttons["player-close"].waitForExistence(timeout: 10))
        XCTAssertFalse(collapse.exists)
        XCTAssertTrue(app.staticTexts["player-artwork-artist"].waitForExistence(timeout: 8))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(collapse.waitForExistence(timeout: 10))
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
