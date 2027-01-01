import StoreKitTest
import XCTest

@MainActor
final class ProPurchaseTests: XCTestCase {
    func testPurchaseAndRefund() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        let catalog = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "YuBing", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: catalog)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        session.storefront = "CHN"
        print("StoreKit UI test storefront", session.storefront)
        defer { session.clearTransactions() }
        func open() {
            let settings = app.descendants(matching: .any).matching(NSPredicate(
                format: "label == '设置' AND (elementType == %d OR elementType == %d)",
                XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.staticText.rawValue
            )).firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 30))
            settings.tap()
            let link = app.buttons["settings-pro"]
            XCTAssertTrue(link.waitForExistence(timeout: 10))
            link.tap()
        }
        app.launch()
        open()
        let buy = app.buttons["pro-buy"]
        XCTAssertTrue(buy.waitForExistence(timeout: 12))
        let loaded = expectation(for: NSPredicate(format: "label CONTAINS '解锁全部功能'"), evaluatedWith: buy)
        let result = XCTWaiter.wait(for: [loaded], timeout: 18)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.staticTexts["iPhone、iPad 和 Apple Watch 通用"].exists)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "YuBing-Pro"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertEqual(result, .completed, buy.label)
        XCTAssertTrue(app.buttons["pro-restore"].isHittable)
        XCTAssertTrue(buy.label.contains("19.90"), buy.label)
        XCTAssertTrue(buy.label.contains("¥") || buy.label.contains("￥") || buy.label.contains("CNY"), buy.label)
        buy.tap()
        let active = app.descendants(matching: .any)["pro-active"].firstMatch
        XCTAssertTrue(active.waitForExistence(timeout: 15))
        app.terminate()
        app.launch()
        open()
        XCTAssertTrue(active.waitForExistence(timeout: 15))
        let transaction = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: transaction.identifier)
        XCTAssertTrue(buy.waitForExistence(timeout: 15))
        XCTAssertFalse(active.exists)
        let restore = app.buttons["pro-restore"]
        XCTAssertTrue(restore.waitForExistence(timeout: 10))
        restore.tap()
        XCTAssertTrue(app.staticTexts["此 Apple 账户暂无可恢复的购买。"].waitForExistence(timeout: 25))
        XCTAssertFalse(active.exists)
        XCTAssertTrue(buy.isEnabled)
    }
}
