import SwiftUI
import UIKit

struct HomeView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openMusicRoute) private var openRoute
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerStore.self) private var player
    let isActive: Bool

    static var usesInlineControls: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-yubing-ui-inline-controls") { return true }
        #endif
        if #available(iOS 26, *) { return false }
        return true
    }

    static func shelves(_ albums: [Album], tablet: Bool) -> [[Album]] {
        guard !albums.isEmpty else { return [] }
        guard tablet, albums.count > 1 else { return [albums] }
        let split = (albums.count + 1) / 2
        return [Array(albums.prefix(split)), Array(albums.dropFirst(split))]
    }

    var body: some View {
        let rows = Self.shelves(library.albums, tablet: UIDevice.current.userInterfaceIdiom == .pad)
        ZStack {
            if rows.isEmpty {
                if library.phase == .loading {
                    ProgressView()
                } else {
                    ContentUnavailableView {
                        Label("ui.home.shelf.empty", systemImage: "square.stack")
                    } actions: {
                        Button("ui.home.shelf.library") { openRoute(.library(.localMusic)) }
                            .buttonStyle(.borderedProminent)
                    }
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(rows.indices, id: \.self) { index in
                        let albums = rows[index]
                        let song = player.currentSong.flatMap { track in
                            albums.contains { $0.id == track.shelfAlbumID } ? track : nil
                        }
                        CoverFlowRow(
                            albums: albums,
                            row: index,
                            focusID: isActive && player.isPlaying ? song?.shelfAlbumID : nil,
                            inlineSong: Self.usesInlineControls ? song : nil
                        )
                    }
                }
                .background(Color.black.ignoresSafeArea())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("ui.navigation.home")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .modifier(HomeTabBackground(empty: rows.isEmpty))
        .toolbarColorScheme(rows.isEmpty ? colorScheme : .dark, for: .tabBar)
    }
}

private struct HomeTabBackground: ViewModifier {
    let empty: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
        } else {
            content
                .toolbarBackground(empty ? Color(uiColor: .systemBackground) : .black, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)
        }
    }
}

struct CoverFlowSelection: Equatable {
    let albumID: Int
    let isDragging: Bool

    func shouldPlayFeedback(after previous: Self) -> Bool {
        // Include the projected landing album on release, but skip automatic playback focus.
        albumID != previous.albumID && (isDragging || previous.isDragging)
    }
}

private struct CoverFlowRow: View {
    let albums: [Album]
    let row: Int
    let focusID: Int?
    let inlineSong: Song?
    @Environment(AppSettings.self) private var settings
    @Environment(\.openMusicRoute) private var openRoute
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedID: Int?
    @GestureState private var drag: CGFloat = 0

    private var selected: Int {
        if let selectedID, let index = albums.firstIndex(where: { $0.id == selectedID }) { return index }
        if let focusID, let index = albums.firstIndex(where: { $0.id == focusID }) { return index }
        return (albums.count - 1) / 2
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let horizontal = size.width >= 540 && size.height < 450
            let volume = inlineSong != nil && settings.playerVolumeControlMode != .hidden
            // Reserve the same space throughout a swipe so the artwork never jumps under the finger.
            let controlsHeight: CGFloat = inlineSong == nil ? 0 : (horizontal || !volume ? 88 : 132)
            let side = max(1, min(size.width * (albums.count == 1 ? 0.68 : 0.56),
                                  (size.height - 62 - controlsHeight) * 0.82, 500))
            let stride = max(66, side * 0.46)
            let focus = selected
            let position = clamped(CGFloat(focus) - drag / stride)
            let current = Int(position.rounded())
            let album = albums[current]
            let selection = CoverFlowSelection(albumID: album.id, isDragging: drag != 0)
            let radius = min(14, Int(size.width / side * 3) + 2)
            let visible = max(0, current - radius)...min(albums.count - 1, current + radius)
            ZStack {
                ForEach(visible, id: \.self) { index in
                    let distance = CGFloat(index) - position
                    cover(albums[index], side: side, distance: distance)
                        .zIndex(-Double(abs(distance)))
                        .onTapGesture {
                            if index == focus { openRoute(.album(albums[index])) }
                            else { select(index) }
                        }
                }
                VStack(spacing: 3) {
                    Text(album.name).font(.title3.bold()).foregroundStyle(.white)
                    if !album.artistText.isEmpty {
                        Text(album.artistText).font(.subheadline).foregroundStyle(.white.opacity(0.76))
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 22)
                .shadow(color: .black, radius: 4)
                .offset(y: side / 2 + 38)
                .allowsHitTesting(false)
                .zIndex(1)
            }
            .offset(y: -32 - controlsHeight / 2)
            .frame(width: size.width, height: size.height)
            .clipped()
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 8)
                .updating($drag) { value, state, _ in state = value.translation.width }
                .onEnded { value in
                    let actual = value.translation.width
                    let projected = value.predictedEndTranslation.width
                    let coast = min(3 * stride, max(-3 * stride, (projected - actual) * 0.45))
                    select(Int(clamped(CGFloat(focus) - (actual + coast) / stride).rounded()))
                }
            )
            .animation(reduceMotion ? nil : .snappy(duration: 0.32), value: drag == 0)
            .sensoryFeedback(.selection, trigger: selection) { previous, next in
                next.shouldPlayFeedback(after: previous)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("home-shelf-\(row)")
            .accessibilityLabel("\(album.name) · \(album.artistText)")
            .accessibilityValue("\(current + 1) / \(albums.count)")
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("ui.home.shelf.open")
            .accessibilityAction { openRoute(.album(album)) }
            .accessibilityAdjustableAction { direction in
                select(focus + (direction == .increment ? 1 : -1))
            }
            .onAppear {
                if selectedID == nil { selectedID = albums[focus].id }
                focusPlayingAlbum()
            }
            .onChange(of: focusID) { focusPlayingAlbum() }
            // Sibling controls keep horizontal slider drags out of the shelf gesture.
            .overlay {
                if let song = inlineSong, album.id == song.shelfAlbumID, drag == 0 {
                    controls(for: song, horizontal: horizontal, volume: volume)
                        .offset(y: side / 2 + 36)
                }
            }
        }
    }

    private func controls(for song: Song, horizontal: Bool, volume: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 28) {
                NowPlayingProgressControl(song: song, onShelf: true)
                if volume && horizontal {
                    NowPlayingVolumeControl(showsRoutePicker: false)
                        .frame(height: 44)
                }
            }
            PlaybackToggleButton(controlDiameter: 44, iconSize: 26)
                .foregroundStyle(.white)
                .accessibilityIdentifier("home-toggle")
            if volume && !horizontal {
                NowPlayingVolumeControl(showsRoutePicker: false)
                    .frame(height: 44)
            }
        }
        .id(song.id)
        .frame(maxWidth: horizontal && volume ? 560 : 340)
        .padding(.horizontal, 28)
    }

    private func focusPlayingAlbum() {
        guard let focusID, focusID != selectedID, let index = albums.firstIndex(where: { $0.id == focusID }) else { return }
        select(index)
    }

    private func clamped(_ position: CGFloat) -> CGFloat {
        min(max(0, position), CGFloat(albums.count - 1))
    }

    private func select(_ index: Int) {
        guard albums.indices.contains(index) else { return }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.34)) { selectedID = albums[index].id }
    }

    private func cover(_ album: Album, side: CGFloat, distance: CGFloat) -> some View {
        let magnitude = abs(distance)
        let tilt = min(magnitude, 1)
        let sign: CGFloat = distance < 0 ? -1 : 1
        let offset = tilt * (reduceMotion ? 0.97 : 0.74) + max(0, magnitude - 1) * 0.17
        return ArtworkImage(url: album.artworkURL, cornerRadius: 4)
            .frame(width: side, height: side)
            .background(Color(white: 0.12), in: .rect(cornerRadius: 4))
            .musicMatchedTransitionSource(for: .album(album))
            .overlay(alignment: .bottom) {
                ArtworkImage(url: album.artworkURL, cornerRadius: 4)
                    .frame(width: side, height: side)
                    .scaleEffect(x: 1, y: -1)
                    .mask(LinearGradient(stops: [.init(color: .white.opacity(0.35), location: 0),
                                                .init(color: .clear, location: 0.44)],
                                         startPoint: .top, endPoint: .bottom))
                    .offset(y: side + 1)
                    .allowsHitTesting(false)
            }
            .contentShape(.rect)
            .rotation3DEffect(.degrees(reduceMotion ? 0 : Double(-sign * tilt * 54)),
                              axis: (x: 0, y: 1, z: 0), perspective: 0.48)
            .scaleEffect(1 - tilt * 0.17)
            .opacity(max(0.24, 1 - Double(magnitude) * 0.115))
            .offset(x: sign * offset * side)
    }
}
