import Foundation

enum WatchPreferenceKey {
    static let streamingQuality = "melox.watch.streamingQuality"
    static let autoPlaySelection = "melox.watch.autoPlaySelection"
    static let previousButtonBehavior = "melox.watch.previousButtonBehavior"
    static let restoresLastSession = "melox.watch.restoresLastSession"
    static let resumesAfterInterruption = "melox.watch.resumesAfterInterruption"
    static let volume = "melox.watch.volume"
    static let reverseCrownVolume = "yubing.watch.reverseCrownVolume"

    static let showsTranslation = "melox.watch.showsTranslation"
    static let showsRomanization = "melox.watch.showsRomanization"
    static let lyricAdvanceTime = "melox.watch.lyricAdvanceTime"
    static let lyricBlurIntensity = "melox.watch.lyricBlurIntensity"
    static let lyricDistanceBlurScale = "melox.watch.lyricDistanceBlurScale"
    static let lyricCurrentLineScale = "melox.watch.lyricCurrentLineScale"
    static let lyricHighRefreshRate = "melox.watch.lyricHighRefreshRate"
    static let lyricDimAmount = "melox.watch.lyricDimAmount"
    static let lyricFocusPosition = "melox.watch.lyricFocusPosition"
    static let lyricUniformBrowsingDimming =
        "melox.watch.lyricUniformBrowsingDimming"
    static let lyricRomanizationFontScale =
        "melox.watch.lyricRomanizationFontScale"
    static let lyricRomanizationOpacity =
        "melox.watch.lyricRomanizationOpacity"

    static let shrinksPausedArtwork = "melox.watch.shrinksPausedArtwork"
    static let showsArtist = "melox.watch.showsArtist"
    static let playerBackgroundBlur = "melox.watch.playerBackgroundBlur"
    static let playerBackgroundDim = "melox.watch.playerBackgroundDim"
    static let playerBackgroundSaturation =
        "melox.watch.playerBackgroundSaturation"
}

nonisolated enum WatchStreamingQuality:
    String,
    CaseIterable,
    Identifiable,
    Sendable
{
    case standard
    case high
    case lossless
    case hiResolution
    case highDefinitionSurround
    case immersiveSurround
    case ultraClearMaster

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: L10n.string("ui.settings.audio_quality.standard")
        case .high: L10n.string("ui.settings.audio_quality.high")
        case .lossless: L10n.string("ui.settings.audio_quality.lossless")
        case .hiResolution: L10n.string("ui.settings.audio_quality.hi_res")
        case .highDefinitionSurround: L10n.string("ui.settings.audio_quality.hd_surround")
        case .immersiveSurround: L10n.string("ui.settings.audio_quality.immersive_surround")
        case .ultraClearMaster: L10n.string("ui.settings.audio_quality.master")
        }
    }

    var badge: String {
        switch self {
        case .hiResolution: "HR"
        case .lossless: "SQ"
        case .high: "HQ"
        default: title
        }
    }

    var apiLevel: String {
        switch self {
        case .standard: "standard"
        case .high: "exhigh"
        case .lossless: "lossless"
        case .hiResolution: "hires"
        case .highDefinitionSurround: "jyeffect"
        case .immersiveSurround: "sky"
        case .ultraClearMaster: "jymaster"
        }
    }

    init?(apiLevel: String) {
        guard let quality = Self.allCases.first(where: {
            $0.apiLevel == apiLevel
        }) else {
            return nil
        }
        self = quality
    }

    var requiresImmersiveType: Bool {
        self == .immersiveSurround
    }

    var prefersExtendedBuffering: Bool {
        switch self {
        case .standard, .high:
            false
        case .lossless, .hiResolution,
             .highDefinitionSurround, .immersiveSurround,
             .ultraClearMaster:
            true
        }
    }

    var playbackFallbacks: [WatchStreamingQuality] {
        switch self {
        case .standard:
            [.standard]
        case .high:
            [.high, .standard]
        case .lossless:
            [.lossless, .high, .standard]
        case .hiResolution:
            [.hiResolution, .lossless, .high, .standard]
        case .highDefinitionSurround:
            [.highDefinitionSurround, .lossless, .high, .standard]
        case .immersiveSurround:
            [
                .immersiveSurround,
                .highDefinitionSurround,
                .lossless,
                .high,
                .standard,
            ]
        case .ultraClearMaster:
            [.ultraClearMaster, .hiResolution, .lossless, .high, .standard]
        }
    }

    func playbackCandidates(
        for availability: WatchSongAudioAvailability
    ) -> [WatchStreamingQuality] {
        playbackFallbacks.filter {
            availability.supports(apiLevel: $0.apiLevel) != false
        }
    }
}

enum WatchPreviousButtonBehavior: String {
    case restartAfterFiveSeconds
    case alwaysPrevious
}

enum WatchLyricsRefreshRate: String, CaseIterable, Identifiable {
    case smooth
    case powerSaving

    var id: String { rawValue }

    private var framesPerSecond: Int { self == .smooth ? 60 : 30 }
    var title: String { "\(framesPerSecond) FPS" }
    var minimumInterval: TimeInterval { 1.0 / Double(framesPerSecond) }
}

enum WatchPreferenceDefaults {
    static func register() {
        UserDefaults.standard.register(
            defaults: [
                WatchPreferenceKey.streamingQuality:
                    WatchStreamingQuality.high.rawValue,
                WatchPreferenceKey.autoPlaySelection: true,
                WatchPreferenceKey.previousButtonBehavior:
                    WatchPreviousButtonBehavior.restartAfterFiveSeconds.rawValue,
                WatchPreferenceKey.restoresLastSession: true,
                WatchPreferenceKey.resumesAfterInterruption: true,
                WatchPreferenceKey.volume: 1.0,
                WatchPreferenceKey.reverseCrownVolume: false,
                WatchPreferenceKey.showsTranslation: true,
                WatchPreferenceKey.showsRomanization: false,
                WatchPreferenceKey.lyricAdvanceTime: 0.2,
                WatchPreferenceKey.lyricBlurIntensity: 0.8,
                WatchPreferenceKey.lyricDistanceBlurScale: 1.05,
                WatchPreferenceKey.lyricCurrentLineScale: 1.02,
                WatchPreferenceKey.lyricHighRefreshRate:
                    WatchLyricsRefreshRate.smooth.rawValue,
                WatchPreferenceKey.lyricDimAmount: 1.0,
                WatchPreferenceKey.lyricFocusPosition: 0.25,
                WatchPreferenceKey.lyricUniformBrowsingDimming: true,
                WatchPreferenceKey.lyricRomanizationFontScale: 0.65,
                WatchPreferenceKey.lyricRomanizationOpacity: 0.9,
                WatchPreferenceKey.shrinksPausedArtwork: false,
                WatchPreferenceKey.showsArtist: true,
                WatchPreferenceKey.playerBackgroundBlur: 18.0,
                WatchPreferenceKey.playerBackgroundDim: 0.62,
                WatchPreferenceKey.playerBackgroundSaturation: 1.15
            ]
        )
    }
}
