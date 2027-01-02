import Foundation

nonisolated struct YuBingWatchLyricsPreferences: Codable, Equatable {
    var showsTranslation: Bool
    var showsRomanization: Bool
    var advanceTime: TimeInterval
    var currentLineScale: Double
    var blurIntensity: Double
    var distanceBlurScale: Double
    var focusCascadeDelay: TimeInterval
    var focusCascadeDelayIncrease: TimeInterval
    var focusCascadeFollowingDelay: TimeInterval
    var focusCascadeDuration: TimeInterval
    var focusCascadeBounceEnabled: Bool
    var focusCascadeBounce: Double
    var focusCascadeBounceGradient: Double
    var focusScaleBounceEnabled: Bool
    var focusScaleBounce: Double
    var focusScaleBounceDuration: TimeInterval
    var dimAmount: Double
    var focusPosition: Double
    var usesUniformDimmingWhileBrowsing: Bool
    var romanizationFontScale: Double
    var romanizationOpacity: Double

    static let standard = YuBingWatchLyricsPreferences(
        showsTranslation: true,
        showsRomanization: false,
        advanceTime: 0.2,
        currentLineScale: 1.02,
        blurIntensity: 0.8,
        distanceBlurScale: 1.05,
        focusCascadeDelay: 0.021,
        focusCascadeDelayIncrease: 0.005,
        focusCascadeFollowingDelay: 0.048,
        focusCascadeDuration: 0.74,
        focusCascadeBounceEnabled: true,
        focusCascadeBounce: 0.26,
        focusCascadeBounceGradient: 0.85,
        focusScaleBounceEnabled: true,
        focusScaleBounce: 0.32,
        focusScaleBounceDuration: 0.58,
        dimAmount: 1,
        focusPosition: 0.25,
        usesUniformDimmingWhileBrowsing: true,
        romanizationFontScale: 0.65,
        romanizationOpacity: 0.9
    )
}
