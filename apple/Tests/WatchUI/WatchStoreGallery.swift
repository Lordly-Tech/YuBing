import XCTest

extension WatchScreens {
    private func capture(_ name: String, delay: TimeInterval = 1.6) {
        Thread.sleep(forTimeInterval: delay)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Gallery-" + name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func playAndCapture(_ track: String, name: String, lineNumber: Int) {
        tapVisible("watch-song-" + track)
        checkPlaying(track)
        capture("player-" + name)
        app.swipeRight()
        capture("queue-" + name)
        app.swipeLeft()
        Thread.sleep(forTimeInterval: 0.95)
        app.swipeLeft()
        Thread.sleep(forTimeInterval: 1.3)
        let line = app.buttons["watch-lyric-" + String(lineNumber)].firstMatch
        for _ in 0..<5 {
            if line.exists && line.isHittable { break }
            scroll()
        }
        if line.exists && line.isHittable {
            line.tap()
            capture("lyrics-" + name, delay: 1.4)
            capture("lyrics-" + name + "-next", delay: 3.6)
            capture("lyrics-" + name + "-later", delay: 3.4)
        }
    }

    func testGalleryLibrary() {
        startMenu("watch-library")
        capture("library")
        playAndCapture("15", name: "starboy", lineNumber: 4)
    }
    func testGalleryFavorites() {
        startMenu("watch-playlists")
        capture("playlists")
        tapVisible("watch-collection-0")
        capture("favorites")
        playAndCapture("10", name: "keyshia", lineNumber: 4)
    }
    func testGalleryPlaylist() {
        startMenu("watch-playlists")
        tapVisible("watch-collection-1")
        capture("evening")
        playAndCapture("14", name: "twinbed", lineNumber: 3)
    }
    func testGalleryChinese() {
        startMenu("watch-library")
        playAndCapture("13", name: "exo", lineNumber: 5)
    }
    func testGalleryAlbums() {
        startMenu("watch-albums")
        capture("albums")
        tapVisible("watch-collection-12")
        capture("record")
        playAndCapture("12", name: "unhappy", lineNumber: 5)
    }
    func testGalleryArtists() {
        startMenu("watch-artists")
        capture("artists")
        tapVisible("watch-collection-1")
        capture("artist")
    }
    func testGalleryTimer() {
        startMenu("watch-timer")
        capture("timer")
    }
    func testGalleryHistory() {
        startMenu("watch-library"); tapVisible("watch-song-15"); checkPlaying("15")
        app.terminate(); startMenu("watch-history")
        XCTAssertTrue(find("watch-song-15").waitForExistence(timeout: 5))
        capture("history")
        scroll()
        capture("history-scroll")
    }
    func testGalleryMenu() {
        startMenu("watch-favorites")
        capture("liked")
        app.terminate(); app.launch(); tapVisible("watch-menu")
        capture("menu")
        scroll()
        capture("menu-scroll")
    }
    func testGallerySearch() {
        startMenu("watch-search")
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        app.typeText("You")
        let submit = app.navigationBars.buttons.matching(
            NSPredicate(format: "label IN %@", ["Search", "搜索", "Done", "完成"])
        ).firstMatch
        XCTAssertTrue(submit.waitForExistence(timeout: 5))
        submit.tap()
        capture("search")
    }
}
