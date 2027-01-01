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
        app.launch(); snap("library"); print(app.debugDescription.prefix(2500))
        let track = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Die For You'")).firstMatch
        if track.exists { track.tap() } else { app.buttons.firstMatch.tap() }
        snap("play"); print(app.debugDescription.prefix(2400))
        for i in 1...4 { app.swipeUp(); snap("page-\(i)") }
    }
}
