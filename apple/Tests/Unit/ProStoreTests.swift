import StoreKitTest
import StoreKit
import XCTest
@testable import YuBing

@MainActor
final class ProStoreTests: XCTestCase {
    func testLocalCatalogAndFreeAccess() async throws {
        let catalog = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "YuBing", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: catalog)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        defer { session.clearTransactions() }
        XCTAssertTrue(session.allTransactions().isEmpty)
        let store = ProStore()
        await store.refresh()
        XCTAssertFalse(store.isPro)
        await store.load()
        let product = try XCTUnwrap(store.product)
        // The host launches before SKTestSession. Run interactive transactions
        // in ProPurchaseTests, which starts a Chinese session before launch.
        XCTAssertEqual(product.id, ProStore.productID)
        XCTAssertEqual(product.type, .nonConsumable)
        XCTAssertGreaterThan(product.price, 0)
        XCTAssertTrue(session.allTransactions().isEmpty)
        XCTAssertFalse(store.isPro)
        XCTAssertNil(store.notice)
    }
}
