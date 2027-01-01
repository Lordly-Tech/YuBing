@preconcurrency import AVFoundation
import Foundation

@MainActor
final class WatchAudioPlaybackEngine: NSObject, AVAudioPlayerDelegate {
    var onEnded: (() -> Void)?
    var onFailure: ((Error) -> Void)?
    private var player: AVAudioPlayer?
    private var pendingPosition: TimeInterval = 0
    var volume: Float = 1 {
        didSet { player?.volume = volume }
    }
    var hasCurrentItem: Bool { player != nil }
    var isPlaying: Bool { player?.isPlaying == true }
    var currentTime: TimeInterval { player?.currentTime ?? pendingPosition }
    var duration: TimeInterval { player?.duration ?? 0 }

    func load(_ url: URL, startAt: TimeInterval, autoplay: Bool) async throws {
        guard url.isFileURL else { throw URLError(.unsupportedURL) }
        unload()
        pendingPosition = startAt
        let player = try AVAudioPlayer(contentsOf: url)
        self.player = player
        player.delegate = self
        player.volume = volume
        player.prepareToPlay()
        player.currentTime = min(max(pendingPosition, 0), player.duration)
        if autoplay && !player.play() { throw CocoaError(.fileReadCorruptFile) }
    }

    func play() { player?.play() }
    func pause() { player?.pause() }
    func seek(to seconds: TimeInterval) {
        pendingPosition = max(seconds, 0)
        if let player { player.currentTime = min(pendingPosition, player.duration) }
    }
    func unload() {
        player?.stop()
        player?.delegate = nil
        player = nil
    }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        guard player === self.player else { return }
        if flag { onEnded?() }
        else { onFailure?(CocoaError(.fileReadCorruptFile)) }
    }
    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        guard player === self.player, let error else { return }
        onFailure?(error)
    }
}
