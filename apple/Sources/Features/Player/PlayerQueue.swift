import SwiftUI

struct PlayerQueue: View {
    @Environment(PlaybackController.self) private var player
    @State private var editMode: EditMode = .inactive

    var body: some View {
        let indices = player.upcomingIndices
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("接下来播放").font(.title3.weight(.bold))
                    Text("\(indices.count) 首").font(.caption).foregroundStyle(.white.opacity(0.65))
                }
                Spacer()
                if !indices.isEmpty {
                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) { editMode = editMode.isEditing ? .inactive : .active }
                    } label: { editMode.isEditing ? Text("完成") : Text("编辑") }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
            if indices.isEmpty {
                ContentUnavailableView("队列中暂无下一首", systemImage: "list.bullet", description: Text("可以从歌曲菜单添加更多歌曲。"))
                    .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(indices, id: \.self) { index in
                        if player.queue.songs.indices.contains(index) {
                            let song = player.queue.songs[index]
                            Button { player.selectQueued(at: index) } label: {
                                HStack(spacing: 9) {
                                    ArtworkView(track: song, radius: 6).frame(width: 38, height: 38)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(song.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                        Text(song.artistTitle).font(.caption).foregroundStyle(.white.opacity(0.62)).lineLimit(1)
                                    }
                                    Spacer(minLength: 5)
                                    if song.duration > 0 { Text(song.duration.playerTime).font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.62)) }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("queued-\(song.title)")
                            .listRowBackground(Color.clear)
                            .listRowSeparatorTint(.white.opacity(0.14))
                            .listRowInsets(EdgeInsets(top: 4, leading: 9, bottom: 4, trailing: 10))
                        }
                    }
                    .onMove { player.moveUpcoming(from: $0, to: $1) }
                    .onDelete { offsets in
                        offsets.compactMap { indices.indices.contains($0) ? indices[$0] : nil }
                            .sorted(by: >).forEach { player.removeUpcoming(at: $0) }
                    }
                }
                .environment(\.editMode, $editMode)
                .listStyle(.plain).scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("player-queue")
        .onChange(of: player.track?.id) { _, _ in editMode = .inactive }
    }
}
