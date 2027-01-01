import SwiftUI

struct WatchSearchView: View {
    @ObservedObject var api: WatchConnectivityStore

    @State private var query = ""
    @State private var results: [WatchSong] = []
    @ScaledMetric(relativeTo: .caption) private var fieldHeight: CGFloat = 32

    private var keywords: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 0) {
            searchField
            if results.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "music.note.list")
                        .font(.title3)
                        .accessibilityHidden(true)
                    if keywords.isEmpty {
                        Text("ui.watch.search.empty.description")
                    } else {
                        Text("ui.watch.search.noResults")
                    }
                }
                .font(.caption2)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                WatchSongList(api: api, songs: results) { EmptyView() }
            }
        }
        .navigationTitle("ui.navigation.search")
        .onChange(of: api.libraryRevision) { search() }
        .onChange(of: keywords) { search() }
    }

    private var searchField: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("ui.watch.search.prompt", text: $query)
                .textFieldStyle(.plain)
                .submitLabel(.search)
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityIdentifier("watch-search-field")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("ui.watch.search.clear")
                .accessibilityIdentifier("watch-search-clear")
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, query.isEmpty ? 10 : 0)
        .frame(maxWidth: 150, minHeight: max(44, fieldHeight))
        .background {
            Capsule().fill(.white.opacity(0.12)).frame(height: fieldHeight)
        }
    }

    private func search() {
        results = keywords.isEmpty ? [] : api.searchSongs(keywords)
    }
}

struct WatchSongLabel: View {
    let song: WatchSong

    var body: some View {
        HStack(spacing: 8) {
            WatchArtwork(url: song.album?.artworkURL) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    Image(systemName: "music.note")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.quaternary)
                }
            }
            .frame(width: 34, height: 34)
            .clipShape(.rect(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 1) {
                Text(song.name)
                    .font(.body)
                    .lineLimit(1)
                Text(song.artistText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}
