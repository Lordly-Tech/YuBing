import StoreKitTest
import StoreKit
import XCTest
@testable import YuBing

@MainActor
final class ProStoreTests: XCTestCase {
    func testLocalPurchaseRestoreAndRefund() async throws {
        let catalog = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "YuBing", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: catalog)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        defer { session.clearTransactions() }
        let store = ProStore.shared
        await store.refresh()
        XCTAssertFalse(store.isPro)
        await store.load()
        let product = try XCTUnwrap(store.product)
        // The host starts before SKTestSession. The UI test selects China before
        // launching the app and checks the exact localized price there.
        XCTAssertEqual(product.id, ProStore.productID)
        XCTAssertEqual(product.type, .nonConsumable)
        XCTAssertGreaterThan(product.price, 0)
        await store.purchase()
        XCTAssertTrue(store.isPro)
        await store.restore()
        XCTAssertNil(store.notice)
        XCTAssertTrue(store.isPro)
        let completed = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: completed.identifier)
        await store.restore()
        XCTAssertFalse(store.isPro)
        XCTAssertEqual(store.notice, .missing)
    }
}
