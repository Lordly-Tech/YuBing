import StoreKitTest
import XCTest

@MainActor
final class ProPurchaseTests: XCTestCase {
    func testPurchaseAndRefund() throws {
        continueAfterFailure = false
        let session = try SKTestSession(configurationFileNamed: "YuBing")
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        session.storefront = "CHN"
        defer { session.clearTransactions() }
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        func open() {
            app.launch()
            let settings = app.tabBars.buttons["设置"]
            XCTAssertTrue(settings.waitForExistence(timeout: 30))
            settings.tap()
            let link = app.buttons["settings-pro"]
            XCTAssertTrue(link.waitForExistence(timeout: 10))
            link.tap()
        }
        open()
        let buy = app.buttons["pro-buy"]
        XCTAssertTrue(buy.waitForExistence(timeout: 12))
        let loaded = expectation(for: NSPredicate(format: "label CONTAINS '解锁全部功能'"), evaluatedWith: buy)
        let result = XCTWaiter.wait(for: [loaded], timeout: 18)
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "YuBing-Pro"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertEqual(result, .completed, buy.label)
        XCTAssertTrue(app.buttons["pro-restore"].isHittable)
        XCTAssertTrue(buy.label.contains("19.90") || buy.label.contains("19.9"), buy.label)
        buy.tap()
        let active = app.descendants(matching: .any)["pro-active"].firstMatch
        XCTAssertTrue(active.waitForExistence(timeout: 15))
        app.terminate()
        open()
        XCTAssertTrue(active.waitForExistence(timeout: 15))
        let transaction = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: transaction.identifier)
        XCTAssertTrue(buy.waitForExistence(timeout: 15))
    }
}
