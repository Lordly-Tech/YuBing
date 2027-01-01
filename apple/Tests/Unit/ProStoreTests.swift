import StoreKitTest
import StoreKit
import XCTest
@testable import YuBing

@MainActor
final class ProStoreTests: XCTestCase {
    func testLocalStoreKitPurchase() async throws {
        let catalog = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "YuBing", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: catalog)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        session.storefront = "CHN"
        defer { session.clearTransactions() }
        let store = ProStore.shared
        await store.refresh()
        XCTAssertFalse(store.isPro)
        await store.load()
        let product = try XCTUnwrap(store.product)
        print("Hosted StoreKit test", session.storefront, await Storefront.current?.countryCode ?? "unknown", product.displayPrice)
        guard product.priceFormatStyle.currencyCode == "CNY",
              product.price == Decimal(string: "19.90") else {
            return XCTFail("Unexpected storefront price \(product.displayPrice)")
        }
        await store.purchase()
        XCTAssertTrue(store.isPro)
        let completed = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: completed.identifier)
        await store.refresh()
        XCTAssertFalse(store.isPro)
    }
}
