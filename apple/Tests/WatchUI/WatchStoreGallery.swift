import XCTest

extension WatchScreens {
    private func capture(_ name: String, delay: TimeInterval = 1.6) {
        Thread.sleep(forTimeInterval: delay)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Gallery-" + name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testGalleryLaunch() {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.buttons["watch-menu"].firstMatch.waitForExistence(timeout: 10))
        capture("launch", delay: 2.5)
    }
}
