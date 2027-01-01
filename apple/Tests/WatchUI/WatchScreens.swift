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
        let following = app.buttons["watch-lyric-3"].firstMatch
        XCTAssertTrue(following.wait(for: \.isSelected, toEqual: true, timeout: 15))
        app.swipeRight()
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["watch-title-15"].waitForExistence(timeout: 8))
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        app.swipeLeft()
        XCTAssertTrue(following.waitForExistence(timeout: 6))
        XCTAssertTrue(following.wait(for: \.isSelected, toEqual: true, timeout: 5))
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
        for _ in 0..<12 {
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

extension WatchScreens {
    func startMenu(_ section: String, arguments: [String] = []) {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + arguments
        app.launch()
        let menu = app.buttons["watch-menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        XCTAssertTrue(find("watch-library").waitForExistence(timeout: 5))
        tapVisible(section)
    }
    func find(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    func scroll() {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.79))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40))
        from.press(forDuration: 0.08, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.25)
        Thread.sleep(forTimeInterval: 0.45)
    }
    func tapVisible(_ id: String) {
        let el = find(id)
        Thread.sleep(forTimeInterval: 0.65)
        for _ in 0..<15 {
            if el.exists && el.isHittable {
                if id == "watch-settings" || id == "watch-import" {
                    XCTAssertFalse(find("watch-device").exists)
                    XCTAssertFalse(find("watch-shuffle").exists)
                    XCTAssertFalse(find("watch-repeat").exists)
                }
                el.tap(); return
            }
            scroll()
        }
        print(app.debugDescription)
        XCTFail("Missing control " + id)
    }
    func checkPlaying(_ id: String) {
        XCTAssertTrue(app.staticTexts["watch-title-"+id].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 8))
    }
    func testAlbums() {
        startMenu("watch-albums"); tapVisible("watch-collection-15")
        tapVisible("watch-song-15"); checkPlaying("15")
    }
    func testArtists() {
        startMenu("watch-artists"); tapVisible("watch-collection-0")
        tapVisible("播放全部")
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 8))
    }
    func testHistory() {
        startMenu("watch-library"); tapVisible("watch-song-15"); checkPlaying("15")
        app.buttons["下一首"].tap(); checkPlaying("10")
        app.terminate(); startMenu("watch-history")
        let newest = find("watch-song-10")
        let previous = find("watch-song-15")
        XCTAssertTrue(newest.waitForExistence(timeout: 5))
        XCTAssertTrue(previous.waitForExistence(timeout: 5))
        XCTAssertLessThan(newest.frame.minY, previous.frame.minY)
        tapVisible("播放全部"); checkPlaying("10")
        app.buttons["下一首"].tap(); checkPlaying("15")
    }
    func testFavorites() {
        startMenu("watch-library")
        let track = app.buttons["watch-song-15"].firstMatch
        XCTAssertTrue(track.waitForExistence(timeout: 6))
        if !track.isHittable { scroll() }
        track.swipeRight(velocity: .slow)
        if app.buttons["收藏"].waitForExistence(timeout: 2) { app.buttons["收藏"].tap() }
        Thread.sleep(forTimeInterval: 1)
        app.terminate(); startMenu("watch-playlists"); tapVisible("watch-collection-0")
        tapVisible("watch-song-15"); checkPlaying("15")
    }
    func testPhoneImportStartsWithoutSelection() {
        startMenu("watch-import")
        XCTAssertTrue(find("watch-import-recent").waitForExistence(timeout: 5))
        XCTAssertFalse(find("watch-import-sync").exists)
    }
    func testPlaylists() {
        startMenu("watch-playlists"); tapVisible("watch-collection-24")
        tapVisible("播放全部"); checkPlaying("11")
        app.buttons["下一首"].tap(); checkPlaying("15")
        app.buttons["上一首"].tap(); checkPlaying("11")
    }
    func testSearch() {
        startMenu("watch-search")
        let field = find("watch-search-field")
        XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertLessThanOrEqual(field.frame.height, 44)
        XCTAssertFalse(find("watch-search-clear").exists)
        // The watch keyboard uses the system language independently of the app.
        // A line break inserts text instead of submitting the search.
        let submit = app.navigationBars.buttons.matching(
            NSPredicate(format: "label IN %@", ["Search", "搜索", "Done", "完成"])
        ).firstMatch
        // Wait for the system input sheet to take focus before sending keys.
        field.tap()
        if !submit.waitForExistence(timeout: 5), field.isHittable {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        }
        XCTAssertTrue(submit.waitForExistence(timeout: 8))
        app.typeText("Orion")
        XCTAssertTrue(submit.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        submit.tap()
        XCTAssertTrue(find("watch-song-15").waitForExistence(timeout: 8))
        XCTAssertTrue(find("watch-search-clear").isHittable)
        XCTAssertFalse(find("watch-song-11").exists)
        tapVisible("watch-song-15"); checkPlaying("15")
    }
    private func startCrownPlayback(volume: String, reversed: Bool = false) {
        startMenu("watch-library", arguments: [
            "-melox.watch.volume", volume,
            "-yubing.watch.reverseCrownVolume", reversed ? "YES" : "NO"
        ])
        tapVisible("watch-song-15")
        checkPlaying("15")
    }

    private func playerVolume() -> Int {
        // XCUITest waits for the Crown to settle longer than the transient
        // volume badge stays visible. Read the persistent VoiceOver value.
        let title = app.staticTexts["watch-title-15"].firstMatch
        let digits = (title.value as? String ?? "").filter(\.isNumber)
        if let value = Int(digits) { return value }
        XCTFail("Missing volume: " + title.debugDescription)
        return -1
    }

    func testCrownVolume() {
        startCrownPlayback(volume: "0.65")
        XCTAssertEqual(playerVolume(), 65)
        // XCUIDevice defines positive deltas as scrolling up on either wrist.
        XCUIDevice.shared.rotateDigitalCrown(delta: 0.25)
        let louder = playerVolume()
        XCTAssertGreaterThan(louder, 65)
        XCUIDevice.shared.rotateDigitalCrown(delta: -0.25)
        let quieter = playerVolume()
        XCTAssertLessThan(quieter, louder)
        XCTAssertTrue(find("watch-volume").waitForNonExistence(timeout: 4))
        app.swipeLeft()
        XCTAssertTrue(find("watch-lyric-0").waitForExistence(timeout: 5))
        XCUIDevice.shared.rotateDigitalCrown(delta: 0.2)
        app.swipeRight()
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 5))
        XCTAssertEqual(playerVolume(), quieter)
        XCUIDevice.shared.rotateDigitalCrown(delta: 0.2)
        XCTAssertGreaterThan(playerVolume(), quieter)
    }

    func testReversedCrownKeepsSavedVolume() {
        startCrownPlayback(volume: "0.65", reversed: true)
        XCTAssertEqual(playerVolume(), 65)
        XCUIDevice.shared.rotateDigitalCrown(delta: 0.25)
        let quieter = playerVolume()
        XCTAssertLessThan(quieter, 65)
        XCUIDevice.shared.rotateDigitalCrown(delta: -0.25)
        XCTAssertGreaterThan(playerVolume(), quieter)
    }

    func testCrownVolumeDoesNotWrapAtLimits() {
        startCrownPlayback(volume: "1.0")
        XCUIDevice.shared.rotateDigitalCrown(delta: 0.25)
        XCTAssertEqual(playerVolume(), 100)
        XCUIDevice.shared.rotateDigitalCrown(delta: -0.25)
        XCTAssertLessThan(playerVolume(), 100)
        app.terminate()
        startCrownPlayback(volume: "0.0")
        XCUIDevice.shared.rotateDigitalCrown(delta: -0.25)
        XCTAssertEqual(playerVolume(), 0)
        XCUIDevice.shared.rotateDigitalCrown(delta: 0.25)
        XCTAssertGreaterThan(playerVolume(), 0)
    }
    func testLineWrapping() {
        startMenu("watch-library", arguments: [
            "-melox.watch.showsRomanization", "YES", "-melox.watch.lyricCurrentLineScale", "1.15"
        ])
        tapVisible("watch-song-12"); checkPlaying("12")
        app.swipeLeft()
        for index in 0...1 {
            let line = app.buttons["watch-lyric-\(index)"].firstMatch
            XCTAssertTrue(line.waitForExistence(timeout: 6))
            XCTAssertTrue(line.wait(for: \.isSelected, toEqual: true, timeout: 14))
            Thread.sleep(forTimeInterval: 0.9)
            let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            capture.name = "wrapped-line-\(index)"
            capture.lifetime = .keepAlways
            add(capture)
            XCTAssertGreaterThan(line.frame.height, 54)
            XCTAssertGreaterThanOrEqual(line.frame.minY, app.frame.minY + 40)
            XCTAssertGreaterThanOrEqual(line.frame.minX, app.frame.minX + 4)
            XCTAssertLessThanOrEqual(line.frame.maxX, app.frame.maxX - 4)
            XCTAssertTrue(line.label.contains(index == 0 ? "到此结束" : "WithoutSpaces"))
        }
    }
    func testSettingsOnlyShowsLocalOptions() {
        startMenu("watch-settings")
        XCTAssertTrue(find("watch-settings-appearance").waitForExistence(timeout: 5))
        XCTAssertFalse(find("watch-settings-behavior").exists)
        XCTAssertFalse(find("watch-settings-audio").exists)
    }
    func testSettingsAppearance() {
        startMenu("watch-settings"); tapVisible("watch-settings-appearance")
        XCTAssertTrue(find("背景模糊").waitForExistence(timeout: 5) || app.sliders.firstMatch.exists)
    }
    func testSettingsLyrics() {
        startMenu("watch-settings"); tapVisible("watch-settings-lyrics")
        XCTAssertFalse(find("watch-highlight").exists)
        let toggle = app.switches["watch-translation"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertTrue(toggle.label.contains("显示歌词翻译"))
        let previous = toggle.value as? String
        let control = toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.5))
        control.tap()
        let changed = expectation(for: NSPredicate(format: "value != %@", previous ?? ""), evaluatedWith: toggle)
        wait(for: [changed], timeout: 5)
        control.tap()
    }
    func testZRemoveDownload() {
        startMenu("watch-library")
        let track = app.buttons["watch-song-13"].firstMatch
        XCTAssertTrue(track.waitForExistence(timeout: 6))
        if !track.isHittable { scroll() }
        track.swipeLeft(velocity: .slow)
        let remove = app.buttons["从手表移除"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5)); remove.tap()
        let confirm = app.buttons["watch-confirm-removal"].firstMatch
        if confirm.waitForExistence(timeout: 3) { confirm.tap() }
        else {
            print(app.debugDescription)
            XCTAssertTrue(remove.waitForExistence(timeout: 5))
            remove.tap()
        }
        XCTAssertTrue(track.waitForNonExistence(timeout: 6))
        app.terminate(); startMenu("watch-library")
        XCTAssertTrue(find("watch-song-15").waitForExistence(timeout: 5))
        XCTAssertFalse(track.exists)
    }
}
