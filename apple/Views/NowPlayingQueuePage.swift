import SwiftUI

struct NowPlayingQueuePage: View {
    @EnvironmentObject private var player: AudioPlayerController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("接下来播放")
                    .font(.title2.bold())

                Spacer()

                Button {
                    player.toggleShuffle()
                } label: {
                    Image(systemName: "shuffle")
                        .frame(width: 40, height: 40)
                        .background(
                            Color.primary.opacity(player.isShuffleEnabled ? 0.24 : 0.1),
                            in: .circle
                        )
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.isShuffleEnabled ? "关闭随机播放" : "开启随机播放")

                Button {
                    player.cycleRepeatMode()
                } label: {
                    Image(systemName: player.repeatMode.symbol)
                        .frame(width: 40, height: 40)
                        .background(
                            Color.primary.opacity(player.repeatMode == .off ? 0.1 : 0.24),
                            in: .circle
                        )
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.repeatMode.title)
            }

            if player.upcomingQueue.isEmpty {
                ContentUnavailableView(
                    "播放队列为空",
                    systemImage: "list.bullet",
                    description: Text("将歌曲加入队列后会显示在这里")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(player.upcomingQueue.enumerated()), id: \.element.id) { position, track in
                            HStack(spacing: 4) {
                                Button {
                                    player.playFromQueue(at: track.index)
                                } label: {
                                    trackLabel(track.item)
                                }
                                .buttonStyle(.plain)

                                Menu {
                                    if position > 0 {
                                        Button {
                                            player.moveUpcomingTrack(at: track.index, by: -1)
                                        } label: {
                                            Label("上移", systemImage: "arrow.up")
                                        }
                                    }
                                    if position < player.upcomingQueue.count - 1 {
                                        Button {
                                            player.moveUpcomingTrack(at: track.index, by: 1)
                                        } label: {
                                            Label("下移", systemImage: "arrow.down")
                                        }
                                    }
                                    Button(role: .destructive) {
                                        player.removeUpcomingTrack(at: track.index)
                                    } label: {
                                        Label("从队列移除", systemImage: "minus.circle")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .frame(width: 44, height: 44)
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .menuIndicator(.hidden)
                                .accessibilityLabel("更多")
                            }

                            if position < player.upcomingQueue.count - 1 {
                                Divider()
                                    .overlay(Color.primary.opacity(0.12))
                                    .padding(.leading, 60)
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.top, 10)
        .padding(.bottom, 12)
    }

    private func trackLabel(_ item: LibraryItem) -> some View {
        let metadata = player.metadataByPath[item.relativePath]
        return HStack(spacing: 12) {
            ArtworkImage(data: metadata?.artworkData, cornerRadius: 6)
                .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 2) {
                Text(metadata?.title ?? item.displayName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                Text(metadata?.artist ?? AppLocalization.string("本地音乐"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
    }
}
