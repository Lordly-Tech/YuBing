import SwiftUI

struct StandardMusicCollectionDetailHero: View {
    @Environment(\.musicCollectionDetailMetrics) private var detailMetrics
    let artworkURL: URL?
    let title: String
    let subtitle: String
    let metadataText: String
    var descriptionText: String? = nil
    let tracks: [Song]
    let sourceID: Int
    let isSaved: Bool
    var isPreparingPlayback = false
    var showsSave = true
    let onToggleSaved: () -> Void
    var onPlayAll: ((Bool) async -> Void)? = nil

    @ViewBuilder
    var body: some View {
        if detailMetrics.usesAdaptiveHeader {
            AdaptiveMusicCollectionHero(
                artworkURL: artworkURL,
                title: title,
                subtitle: subtitle,
                metadataText: metadataText,
                descriptionText: descriptionText,
                tracks: tracks,
                sourceID: sourceID,
                isSaved: isSaved,
                isPreparingPlayback: isPreparingPlayback,
                showsSave: showsSave,
                onToggleSaved: onToggleSaved,
                onPlayAll: onPlayAll
            )
        } else {
            standardHero
        }
    }

    private var standardHero: some View {
        VStack(spacing: 0) {
            ArtworkImage(url: artworkURL, cornerRadius: 12)
                .containerRelativeFrame(.horizontal) { width, _ in
                    min(width * 0.68, 300)
                }
                .shadow(color: .black.opacity(0.18), radius: 18, y: 10)

            Text(title)
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.top, 24)
                .padding(.horizontal, 24)

            Text(subtitle)
                .font(.title3)
                .lineLimit(1)
                .padding(.top, 8)

            Text(metadataText)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 7)

            MusicCollectionPrimaryActions(
                tracks: tracks,
                sourceID: sourceID,
                isSaved: isSaved,
                isPreparingPlayback: isPreparingPlayback,
                onToggleSaved: onToggleSaved,
                onPlayAll: onPlayAll,
                showsSave: showsSave
            )
                .padding(.top, 17)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 26)
        .padding(.bottom, 22)
    }
}

struct MusicCollectionPrimaryActions: View {
    let tracks: [Song]
    let sourceID: Int
    let isSaved: Bool
    let isPreparingPlayback: Bool
    let onToggleSaved: () -> Void
    let onPlayAll: ((Bool) async -> Void)?

    @Environment(PlayerStore.self) private var player
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.musicCollectionDetailMetrics) private var detailMetrics

    var body: some View {
        MusicGlassGroup(spacing: detailMetrics.usesAdaptiveHeader ? 10 : 14) {
            HStack(spacing: detailMetrics.usesAdaptiveHeader ? 10 : 14) {
                Button {
                    Task {
                        if let onPlayAll {
                            await onPlayAll(true)
                        } else {
                            await player.playAll(
                                tracks,
                                sourceID: sourceID,
                                shuffled: true
                            )
                        }
                    }
                } label: {
                    Image(systemName: "shuffle")
                        .font(.title2.weight(.semibold))
                        .frame(width: 30, height: 30)
                }
                .musicGlassButton()
                .buttonBorderShape(.circle)
                .controlSize(detailMetrics.usesAdaptiveHeader ? .regular : .large)
                .disabled(tracks.isEmpty || isPreparingPlayback)
                .accessibilityLabel("ui.player.shuffle")

                Button {
                    Task {
                        if let onPlayAll {
                            await onPlayAll(false)
                        } else {
                            await player.playAll(
                                tracks,
                                sourceID: sourceID
                            )
                        }
                    }
                } label: {
                    Group {
                        if isPreparingPlayback {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("ui.common.preparing")
                            }
                        } else {
                            Label("ui.common.play", systemImage: "play.fill")
                        }
                    }
                    .font(detailMetrics.usesAdaptiveHeader ? .body.weight(.semibold) : .title3.weight(.bold))
                    .frame(minWidth: detailMetrics.usesAdaptiveHeader ? 76 : 116, minHeight: 30)
                }
                .musicGlassButton(prominent: true)
                .buttonBorderShape(.capsule)
                .controlSize(detailMetrics.usesAdaptiveHeader ? .regular : .large)
                .tint(primaryActionBackground)
                .foregroundStyle(primaryActionForeground)
                .disabled(tracks.isEmpty || isPreparingPlayback)

                if showsSave { Button(action: onToggleSaved) {
                    Image(
                        systemName: isSaved ? "checkmark" : "plus"
                    )
                    .font(.title2.weight(.semibold))
                    .frame(width: 30, height: 30)
                }
                .musicGlassButton()
                .buttonBorderShape(.circle)
                .controlSize(detailMetrics.usesAdaptiveHeader ? .regular : .large)
                .accessibilityLabel(
                    isSaved
                        ? L10n.string("ui.common.unfavorite")
                        : L10n.string("ui.common.favorite")
                ) }
            }
        }
    }

    var showsSave = true

    private var primaryActionBackground: Color {
        if detailMetrics.usesAdaptiveHeader { return .accentColor }
        return colorScheme == .dark ? .white : .black
    }

    private var primaryActionForeground: Color {
        if detailMetrics.usesAdaptiveHeader { return .white }
        return colorScheme == .dark ? .black : .white
    }
}

struct ExpandablePlaylistDescription: View {
    let description: String
    var horizontalPadding: CGFloat = 20

    @State private var isExpanded = false

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                isExpanded.toggle()
            }
        } label: {
            Text(
                "\(description)  \(Text(isExpanded ? L10n.string("ui.common.collapse") : L10n.string("ui.common.more")).bold())"
            )
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .lineLimit(isExpanded ? nil : 3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, horizontalPadding)
        .accessibilityLabel(
            isExpanded
                ? L10n.string("ui.playlists.collapse_description")
                : L10n.string("ui.playlists.expand_description")
        )
    }
}

struct MusicCollectionArtworkBackdrop: View {
    let blurredArtworkImage: CGImage?
    let palette: ArtworkDetailPalette

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                palette.backgroundColor

                if let blurredArtworkImage {
                    Image(decorative: blurredArtworkImage, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .opacity(0.22)
                        .transition(.opacity)
                }

                LinearGradient(
                    colors: backdropOverlayColors,
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var backdropOverlayColors: [Color] {
        if palette.prefersDarkAppearance {
            return [
                .black.opacity(0.08),
                .black.opacity(0.24),
                .black.opacity(0.40),
            ]
        }
        return [
            .white.opacity(0.06),
            .white.opacity(0.16),
            .white.opacity(0.30),
        ]
    }
}

struct MusicGlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing, content: content)
        } else {
            content()
        }
    }
}

extension View {
    @ViewBuilder
    func musicGlassButton(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if prominent { buttonStyle(.glassProminent) }
            else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent) }
            else { buttonStyle(.bordered) }
        }
    }
}
