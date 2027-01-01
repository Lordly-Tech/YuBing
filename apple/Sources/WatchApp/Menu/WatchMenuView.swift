import SwiftUI
import UIKit

struct WatchMenuView: View {
    @EnvironmentObject private var coordinator: WatchPlaybackCoordinator

    let api: WatchConnectivityStore
    @State private var showsTimer = false

    var body: some View {
        List {
            Section {
                NavigationLink {
                    WatchLibrarySongsView(api: api)
                } label: {
                    Label("ui.library.songs", systemImage: "music.note")
                }
                .accessibilityIdentifier("watch-library")
                NavigationLink(value: WatchCollectionDetailRoute(
                    kind: .playlists, id: 0, name: L10n.string("ui.navigation.library.liked_songs")
                )) {
                    Label("ui.navigation.library.liked_songs", systemImage: "heart.fill")
                }
                .accessibilityIdentifier("watch-favorites")
                NavigationLink(value: WatchCollectionRoute(kind: .playlists)) {
                    Label("ui.common.playlists", systemImage: "music.note.list")
                }
                .accessibilityIdentifier("watch-playlists")
                NavigationLink(value: WatchCollectionRoute(kind: .albums)) {
                    Label("ui.watch.albums", systemImage: "square.stack")
                }
                .accessibilityIdentifier("watch-albums")
                NavigationLink(value: WatchCollectionRoute(kind: .artists)) {
                    Label("ui.watch.artists", systemImage: "music.mic")
                }
                .accessibilityIdentifier("watch-artists")
                NavigationLink {
                    WatchLibrarySongsView(api: api, recent: true)
                } label: {
                    Label("ui.navigation.recently_played", systemImage: "clock.arrow.circlepath")
                }
                .accessibilityIdentifier("watch-history")
                NavigationLink {
                    WatchSearchView(api: api)
                } label: {
                    Label("ui.navigation.search", systemImage: "magnifyingglass")
                }
                .accessibilityIdentifier("watch-search")
            } header: {
                Text("ui.watch.offline")
            }

            Section("ui.settings.playback.section.playback") {
                NavigationLink {
                    WatchQueueView()
                        .navigationTitle("ui.player.queue")
                } label: {
                    Label("ui.player.queue", systemImage: "list.bullet")
                }

                Button { showsTimer = true } label: {
                    Label(coordinator.standalone.sleepTimer.isActive ? "ui.sleep_timer.active" : "ui.sleep_timer.title",
                          systemImage: "moon.zzz")
                }
                .accessibilityIdentifier("watch-timer")
            }

            Section {
                NavigationLink {
                    WatchSettingsView()
                } label: {
                    Label("ui.settings.title", systemImage: "gearshape")
                }
                .accessibilityIdentifier("watch-settings")

                WatchDownloadButton(api: api)
            }
        }
        .navigationTitle("鱼饼")
        .sheet(isPresented: $showsTimer) { PlaybackSleepTimerSheet() }
    }
}

struct WatchDownloadButton: View {
    let api: WatchConnectivityStore

    var body: some View {
        NavigationLink {
            WatchPhoneImportView(api: api)
        } label: {
            Label("ui.watch.account.import_iphone", systemImage: "arrow.down.circle")
        }
        .accessibilityIdentifier("watch-import")
    }
}

private struct WatchPhoneImportView: View {
    @ObservedObject var api: WatchConnectivityStore
    @State private var selected = Set<Int64>()
    @State private var pendingLibrary: [Int64]?
    @State private var refreshFailed = false
    @State private var showsProgress = false

    private var tracks: [WatchRecentTrack] { api.phoneRecent ?? [] }
    private var available: [Int64] { api.missingDownloads(tracks.map(\.id)) }
    private var chosen: [Int64] { available.filter { selected.contains($0) } }

    private func start(_ ids: [Int64]) {
        guard api.requestDownloads(ids) else { return }
        selected.removeAll()
        showsProgress = true
    }

    var body: some View {
        List {
            if !api.downloads.isEmpty {
                Button { showsProgress = true } label: {
                    Label("ui.watch.transfer.title", systemImage: "arrow.down.circle")
                }
            }
            Section {
                if !api.isPhoneReachable {
                    Label("ui.watch.unreachable", systemImage: "iphone.slash")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if api.phoneRecent == nil || (api.isPhoneReachable && refreshFailed) {
                    Text("ui.watch.openPhone").foregroundStyle(.secondary)
                }
                if api.phoneRecent != nil && tracks.isEmpty {
                    Text("ui.library.no_history").foregroundStyle(.secondary)
                } else if !tracks.isEmpty {
                    if !available.isEmpty {
                        let allSelected = chosen.count == available.count
                        Button {
                            selected = allSelected ? [] : Set(available)
                        } label: {
                            Label(L10n.string(allSelected ? "ui.watch.import.clear" : "ui.watch.import.select"),
                                  systemImage: allSelected ? "minus.circle" : "checkmark.circle")
                        }
                        .accessibilityIdentifier("watch-import-select")
                    }
                    ForEach(tracks) { track in
                        trackRow(track)
                    }
                }
                Button {
                    refreshFailed = false
                    api.refreshPhoneRecent { refreshFailed = true }
                } label: {
                    Label("ui.watch.import.refresh", systemImage: "arrow.clockwise")
                }
            } header: {
                Text("ui.watch.import.recent").accessibilityIdentifier("watch-import-recent")
                    .textCase(nil)
            }
            if api.canSync {
                Section {
                    Button { pendingLibrary = api.missingDownloads(nil) } label: {
                        Label("ui.watch.import.library", systemImage: "music.note.list")
                    }
                    .accessibilityIdentifier("watch-import-library")
                }
            }
        }
        .navigationTitle("ui.watch.account.import_iphone")
        .navigationDestination(isPresented: $showsProgress) { WatchImportProgressView(api: api) }
        .safeAreaInset(edge: .bottom) {
            if !chosen.isEmpty {
                Button {
                    start(chosen)
                } label: {
                    Text(L10n.format("ui.watch.import.sync", chosen.count))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("watch-import-sync")
            }
        }
        .confirmationDialog(L10n.format("ui.watch.import.confirm", pendingLibrary?.count ?? 0),
                            isPresented: Binding(get: { pendingLibrary != nil },
                                                 set: { if !$0 { pendingLibrary = nil } }),
                            titleVisibility: .visible, presenting: pendingLibrary) { ids in
            Button("ui.watch.import.library") {
                start(ids)
            }
            Button("ui.watch.import.cancel", role: .cancel) {}
        }
        .onAppear {
            if !api.isPhoneReachable { api.activate() }
        }
        .onChange(of: api.isPhoneReachable, initial: true) {
            refreshFailed = false
            if api.isPhoneReachable { api.refreshPhoneRecent() }
        }
        .onChange(of: api.phoneRecent) { refreshFailed = false }
        .onChange(of: available) { selected.formIntersection(available) }
    }

    private func trackRow(_ track: WatchRecentTrack) -> some View {
        let downloaded = api.offlineTracks[track.id] != nil
        let pending = !downloaded && !available.contains(track.id)
        let checked = selected.contains(track.id)
        return Button {
            if !selected.insert(track.id).inserted { selected.remove(track.id) }
        } label: {
            HStack(spacing: 7) {
                Group {
                    if let data = track.artwork, let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        Image(systemName: "music.note").foregroundStyle(.secondary)
                    }
                }
                .frame(width: 34, height: 34)
                .background(.white.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: track.title).font(.headline)
                    Text(verbatim: track.artist).font(.caption2).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: downloaded ? "checkmark.icloud" : pending ? "clock" : checked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(checked && !downloaded ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
            }
        }
        .disabled(downloaded || pending)
        .accessibilityValue(downloaded ? Text("ui.watch.import.downloaded") : Text(""))
        .accessibilityAddTraits(checked ? .isSelected : [])
        .accessibilityIdentifier("watch-import-track-\(track.id)")
    }
}

private struct WatchImportProgressView: View {
    @ObservedObject var api: WatchConnectivityStore

    private func title(_ id: Int64) -> String {
        api.phoneRecent?.first { $0.id == id }?.title
            ?? api.catalog.tracks.first { $0.id == id }?.title
            ?? api.offlineTracks[id]?.track.title ?? String(id)
    }

    private func status(_ phase: WatchTransferUpdate.Phase) -> String {
        switch phase {
        case .waiting: return L10n.string(api.isPhoneReachable ? "ui.watch.transfer.preparing" : "ui.watch.transfer.waiting")
        case .preparing: return L10n.string("ui.watch.transfer.preparing")
        case .sending: return L10n.string("ui.watch.transfer.sending")
        case .saving: return L10n.string("ui.watch.transfer.saving")
        case .installed: return L10n.string("ui.watch.transfer.complete")
        case .failed: return L10n.string("ui.watch.transfer.failed")
        }
    }

    var body: some View {
        let items = api.downloads.values
        let done = items.filter { $0.phase == .installed }.count
        let failed = items.filter { $0.phase == .failed }
        let progress = items.reduce(0.0) { $0 + $1.fraction } / Double(max(items.count, 1))
        let active = items.filter { $0.phase != .installed && $0.phase != .failed && $0.phase != .waiting }
        List {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(verbatim: "\(done) / \(items.count)")
                    Spacer()
                    Text(verbatim: "\(Int(progress * 100))%").foregroundStyle(Color.accentColor)
                }
                .monospacedDigit()
                ProgressView(value: progress).progressViewStyle(.linear).tint(Color.accentColor)
                if active.isEmpty {
                    Text(status(done == items.count ? .installed : done + failed.count == items.count ? .failed : .waiting))
                        .font(.footnote)
                }
            }
            .accessibilityIdentifier("watch-transfer-progress")
            ForEach(active.sorted { $0.id < $1.id }, id: \.id) { item in
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: title(item.id)).lineLimit(1)
                    Text(status(item.phase)).font(.caption2).foregroundStyle(.secondary)
                    if item.phase == .sending {
                        ProgressView(value: item.fraction).progressViewStyle(.linear)
                    }
                }
            }
            if !failed.isEmpty {
                Button(L10n.format("ui.watch.transfer.retry", failed.count)) {
                    api.requestDownloads(failed.map(\.id))
                }
                ForEach(failed, id: \.id) { item in
                    Label(title(item.id), systemImage: "exclamationmark.circle").foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("ui.watch.transfer.title")
    }
}
