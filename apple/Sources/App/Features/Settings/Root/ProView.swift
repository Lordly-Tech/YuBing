import SwiftUI
import StoreKit

struct ProView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.colorScheme) private var appearance
    private let store = ProStore.shared
    private let gold = Color("AccentColor")
    private let honey = Color(red: 1, green: 0.83, blue: 0.51)

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                recordCard
                VStack(spacing: 0) {
                    benefit("infinity", "ui.pro.unlimited", "ui.pro.sources")
                    Divider().padding(.leading, 62)
                    benefit("checkmark.seal", "ui.pro.once", "ui.pro.devices")
                }
                .background { SettingsCardBackground() }
                checkout
            }
            .frame(maxWidth: 510)
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 100)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("ui.pro.name")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.isPro) { await store.load() }
    }

    private var recordCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ui.pro.name").font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(honey)
            Text(store.isPro ? "ui.pro.active" : "ui.pro.headline")
                .font(.headline).foregroundStyle(.white)
            Spacer(minLength: 46)
            if !store.isPro {
                let count = library.localSongs.count + library.network.totalCount
                let limit = ImportLimitReached.freeLimit
                Text(L10n.format("ui.pro.count", count, limit))
                    .font(.footnote.weight(.medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.86))
                ProgressView(value: Double(min(count, limit)), total: Double(limit))
                    .tint(honey).environment(\.colorScheme, .dark)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 208, alignment: .topLeading)
        .background(alignment: .topTrailing) {
            ZStack {
                Circle().fill(AngularGradient(colors: [.black, .brown, .black, .black, .gray, .black], center: .center))
                ForEach(0..<24, id: \.self) { i in
                    Circle().stroke(honey.opacity(0.21), lineWidth: 0.7).padding(CGFloat(i * 3 + 3))
                }
                Circle().fill(LinearGradient(colors: [honey, .brown], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 78, height: 78)
                Circle().fill(.black).frame(width: 12, height: 12)
            }.frame(width: 236, height: 236).offset(x: 67, y: -40)
                .overlay(LinearGradient(colors: [Color(white: 0.09), .clear], startPoint: .leading, endPoint: .center))
                .accessibilityHidden(true)
        }
        .background(LinearGradient(colors: [Color(white: 0.09), Color(red: 0.27, green: 0.18, blue: 0.09)],
                                   startPoint: .leading, endPoint: .bottomTrailing))
        .clipShape(.rect(cornerRadius: 26))
    }

    private func benefit(_ icon: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title2.weight(.medium)).foregroundStyle(gold).frame(width: 30)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.body.weight(.semibold))
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }.padding(.horizontal, 18).padding(.vertical, 17)
    }

    @ViewBuilder private var checkout: some View {
        if store.isPro {
            Label("ui.pro.active", systemImage: "checkmark.circle.fill").foregroundStyle(gold)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("pro-active")
        } else {
            VStack(spacing: 12) {
                Button {
                    Task {
                        if store.product == nil { await store.load() }
                        else { await store.purchase() }
                    }
                } label: {
                    Group {
                        if store.activity != nil || (store.product == nil && store.notice == nil) { ProgressView().tint(appearance == .dark ? .black : .white) }
                        else if let price = store.product?.displayPrice { Text(L10n.format("ui.pro.buy", price)) }
                        else { Text("ui.pro.retry") }
                    }
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 56)
                    .foregroundStyle(appearance == .dark ? Color.black : .white)
                    .background(gold, in: .capsule)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pro-buy")
                if let notice = store.notice {
                    Text(L10n.string("ui.pro." + notice.rawValue))
                        .font(.footnote).multilineTextAlignment(.center).foregroundStyle(.secondary)
                }
                Button("ui.pro.restore") { Task { await store.restore() } }
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    .accessibilityIdentifier("pro-restore")
            }.disabled(store.activity != nil)
        }
    }
}
