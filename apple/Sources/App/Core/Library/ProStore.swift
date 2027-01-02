import Foundation
import Observation
import StoreKit

nonisolated struct ImportLimitReached: LocalizedError {
    static let freeLimit = 10
    var errorDescription: String? { L10n.format("ui.pro.limit", Self.freeLimit) }
}

// Only the selected service is being replaced. The remaining slots shown in
// the alert refer to new songs, not the tracks already in the saved catalog.
nonisolated struct ServiceImportLimit: LocalizedError, Sendable {
    let capacity: Int
    let remaining: Int
    let replacing: Bool

    init(local: Int, counts: [UUID: Int], serviceID: UUID) {
        let used = local + counts.values.reduce(0, +)
        remaining = max(0, ImportLimitReached.freeLimit - used)
        capacity = max(0, ImportLimitReached.freeLimit - used + (counts[serviceID] ?? 0))
        replacing = counts[serviceID] != nil
    }

    func check(_ count: Int) throws {
        if count > capacity { throw self }
    }

    var errorDescription: String? {
        L10n.format(replacing ? "ui.pro.service_refresh_limit" : "ui.pro.service_limit",
                    ImportLimitReached.freeLimit, remaining)
    }
}

@MainActor @Observable
final class ProStore {
    static let shared = ProStore()
    nonisolated static let productID = "top.lordly.yubing.pro"

    enum Activity { case loading, buying, restoring }
    enum Notice: String {
        case unavailable, pending, verification, failed, missing, restoreFailed
    }

    private(set) var isPro = false
    private(set) var product: Product?
    private(set) var activity: Activity?
    private(set) var notice: Notice?
    @ObservationIgnored private var listener: Task<Void, Never>?
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var checked = false

    func start() {
        guard listener == nil else { return }
        listener = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                guard let self, !Task.isCancelled else { return }
                await self.accept(result)
            }
        }
        Task {
            for await result in StoreKit.Transaction.unfinished { await accept(result) }
            await refresh()
        }
    }

    func hasAccess() async -> Bool {
        if !checked { await refresh() }
        return isPro
    }

    func refresh() async {
        let version = revision
        var active = false
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case let .verified(transaction) = result,
                  transaction.productID == Self.productID, transaction.productType == .nonConsumable,
                  transaction.revocationDate == nil else { continue }
            active = true
            break
        }
        // A purchase or refund can arrive while enumerating the older snapshot.
        guard revision == version, !Task.isCancelled else { return }
        revision += 1
        isPro = active
        checked = true
        if active { notice = nil }
    }

    func load() async {
        guard activity == nil, !isPro else { return }
        activity = .loading
        defer { activity = nil }
        do {
            product = try await Product.products(for: [Self.productID]).first {
                $0.id == Self.productID && $0.type == .nonConsumable
            }
            if product == nil { notice = .unavailable }
            else if notice == .unavailable { notice = nil }
        } catch {
            if !Task.isCancelled { product = nil; notice = .unavailable }
        }
    }

    func purchase() async {
        guard activity == nil, !isPro, let product else { return }
        activity = .buying
        notice = nil
        defer { activity = nil }
        do {
            switch try await product.purchase() {
            case .success(let result): await accept(result)
            case .pending: if !isPro { notice = .pending }
            case .userCancelled: break
            @unknown default: notice = .failed
            }
        } catch StoreKitError.userCancelled { }
        catch { notice = .failed }
    }

    func restore() async {
        guard activity == nil else { return }
        activity = .restoring
        notice = nil
        defer { activity = nil }
        do {
            try await AppStore.sync()
            await refresh()
            if !isPro { notice = .missing }
        } catch StoreKitError.userCancelled { }
        catch { notice = .restoreFailed }
    }

    private func accept(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard result.unsafePayloadValue.productID == Self.productID else { return }
        guard case let .verified(transaction) = result, transaction.productType == .nonConsumable else {
            notice = .verification
            return
        }
        revision += 1
        checked = true
        isPro = transaction.revocationDate == nil
        notice = nil
        await transaction.finish()
        if transaction.revocationDate != nil { await refresh() }
    }

    deinit { listener?.cancel() }
}
