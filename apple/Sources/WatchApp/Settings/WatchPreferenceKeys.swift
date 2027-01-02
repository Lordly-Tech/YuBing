import Foundation

enum WatchPreferenceKey {
    static let streamingQuality = "yubing.watch.streamingQuality"
    static let autoPlaySelection = "yubing.watch.autoPlaySelection"
    static let previousButtonBehavior = "yubing.watch.previousButtonBehavior"
    static let restoresLastSession = "yubing.watch.restoresLastSession"
    static let resumesAfterInterruption = "yubing.watch.resumesAfterInterruption"
    static let volume = "yubing.watch.volume"
    static let lyricsAlwaysOn = "yubing.watch.lyricsAlwaysOn"

    static let showsTranslation = "yubing.watch.showsTranslation"
    static let showsRomanization = "yubing.watch.showsRomanization"
    static let lyricAdvanceTime = "yubing.watch.lyricAdvanceTime"
    static let lyricBlurIntensity = "yubing.watch.lyricBlurIntensity"
    static let lyricDistanceBlurScale = "yubing.watch.lyricDistanceBlurScale"
    static let lyricCurrentLineScale = "yubing.watch.lyricCurrentLineScale"
    static let lyricHighRefreshRate = "yubing.watch.lyricHighRefreshRate"
    static let lyricDimAmount = "yubing.watch.lyricDimAmount"
    static let lyricFocusPosition = "yubing.watch.lyricFocusPosition"
    static let lyricUniformBrowsingDimming =
        "yubing.watch.lyricUniformBrowsingDimming"
    static let lyricRomanizationFontScale =
        "yubing.watch.lyricRomanizationFontScale"
    static let lyricRomanizationOpacity =
        "yubing.watch.lyricRomanizationOpacity"

    static let shrinksPausedArtwork = "yubing.watch.shrinksPausedArtwork"
    static let playerBackgroundBlur = "yubing.watch.playerBackgroundBlur"
    static let playerBackgroundDim = "yubing.watch.playerBackgroundDim"
    static let playerBackgroundSaturation =
        "yubing.watch.playerBackgroundSaturation"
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
                WatchPreferenceKey.lyricsAlwaysOn: false,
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
                WatchPreferenceKey.playerBackgroundBlur: 18.0,
                WatchPreferenceKey.playerBackgroundDim: 0.62,
                WatchPreferenceKey.playerBackgroundSaturation: 1.15
            ]
        )
    }
}

extension WatchPreferenceDefaults {
    /// Copies any values stored under the old `melox.watch.*` keys to their
    /// new `yubing.watch.*` equivalents. Runs once; no-ops on every subsequent
    /// launch.
    static func migrateFromLegacyKeysIfNeeded() {
        let migrationKey = "yubing.watch.migratedFromMelox"
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: migrationKey) else { return }
        let pairs: [(String, String)] = [
            ("melox.watch.streamingQuality",         WatchPreferenceKey.streamingQuality),
            ("melox.watch.autoPlaySelection",         WatchPreferenceKey.autoPlaySelection),
            ("melox.watch.previousButtonBehavior",    WatchPreferenceKey.previousButtonBehavior),
            ("melox.watch.restoresLastSession",       WatchPreferenceKey.restoresLastSession),
            ("melox.watch.resumesAfterInterruption",  WatchPreferenceKey.resumesAfterInterruption),
            ("melox.watch.volume",                    WatchPreferenceKey.volume),
            ("melox.watch.showsTranslation",          WatchPreferenceKey.showsTranslation),
            ("melox.watch.showsRomanization",         WatchPreferenceKey.showsRomanization),
            ("melox.watch.lyricAdvanceTime",          WatchPreferenceKey.lyricAdvanceTime),
            ("melox.watch.lyricBlurIntensity",        WatchPreferenceKey.lyricBlurIntensity),
            ("melox.watch.lyricDistanceBlurScale",    WatchPreferenceKey.lyricDistanceBlurScale),
            ("melox.watch.lyricCurrentLineScale",     WatchPreferenceKey.lyricCurrentLineScale),
            ("melox.watch.lyricHighRefreshRate",      WatchPreferenceKey.lyricHighRefreshRate),
            ("melox.watch.lyricDimAmount",            WatchPreferenceKey.lyricDimAmount),
            ("melox.watch.lyricFocusPosition",        WatchPreferenceKey.lyricFocusPosition),
            ("melox.watch.lyricUniformBrowsingDimming", WatchPreferenceKey.lyricUniformBrowsingDimming),
            ("melox.watch.lyricRomanizationFontScale",  WatchPreferenceKey.lyricRomanizationFontScale),
            ("melox.watch.lyricRomanizationOpacity",    WatchPreferenceKey.lyricRomanizationOpacity),
            ("melox.watch.shrinksPausedArtwork",      WatchPreferenceKey.shrinksPausedArtwork),
            ("melox.watch.playerBackgroundBlur",      WatchPreferenceKey.playerBackgroundBlur),
            ("melox.watch.playerBackgroundDim",       WatchPreferenceKey.playerBackgroundDim),
            ("melox.watch.playerBackgroundSaturation", WatchPreferenceKey.playerBackgroundSaturation),
        ]
        for (old, new) in pairs {
            guard defaults.object(forKey: new) == nil,
                  let value = defaults.object(forKey: old) else { continue }
            defaults.set(value, forKey: new)
            defaults.removeObject(forKey: old)
        }
        defaults.set(true, forKey: migrationKey)
    }
}
