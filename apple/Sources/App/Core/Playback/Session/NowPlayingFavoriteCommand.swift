import Foundation
import MediaPlayer
import Observation

@MainActor
final class NowPlayingFavoriteCommand {
    private let command = MPRemoteCommandCenter.shared().likeCommand
    private let library: LibraryStore
    private let settings: AppSettings
    private var songID: Int?
    private var observationGeneration = 0
    private var target: Any?

    init(library: LibraryStore, settings: AppSettings) {
        self.library = library
        self.settings = settings
        command.isEnabled = false
        command.isActive = false
    }

    deinit {
        if let target { command.removeTarget(target) }
    }

    func represent(_ item: Song?) {
        let song = item
        guard song?.id != songID else { return }
        songID = song?.id
        observationGeneration += 1
        if let target { command.removeTarget(target) }
        target = nil
        command.isEnabled = false
        command.isActive = false
        guard let song else { return }

        target = command.addTarget { @Sendable [weak self] event in
            guard let feedback = event as? MPFeedbackCommandEvent else { return .commandFailed }
            let isLiked = !feedback.isNegative
            let handle: @MainActor @Sendable () -> MPRemoteCommandHandlerStatus = { [weak self] in
                self?.setLiked(isLiked, for: song) ?? .noActionableNowPlayingItem
            }
            if Thread.isMainThread { return MainActor.assumeIsolated(handle) }
            return DispatchQueue.main.sync(execute: handle)
        }

        observe(song, generation: observationGeneration)
    }

    private func observe(_ song: Song, generation: Int) {
        let state = withObservationTracking {
            let enabled = settings.systemFavoriteCommandEnabled
            let liked = enabled && library.contains(song: song)
            let title = L10n.string(liked ? "ui.common.unfavorite" : "ui.common.favorite", locale: settings.appLanguage.locale)
            return (enabled: enabled, liked: liked, title: title)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.observationGeneration == generation else { return }
                self.observe(song, generation: generation)
            }
        }
        command.localizedTitle = state.title
        command.localizedShortTitle = state.title
        command.isActive = state.liked
        command.isEnabled = state.enabled
    }

    func setLiked(_ liked: Bool, for song: Song) -> MPRemoteCommandHandlerStatus {
        guard songID == song.id, settings.systemFavoriteCommandEnabled else {
            return .noActionableNowPlayingItem
        }
        library.setSongLiked(song, isLiked: liked)
        return .success
    }
}
