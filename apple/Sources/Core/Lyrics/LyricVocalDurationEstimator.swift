// Adapted from MeloX contributors, GPL-3.0.
// https://github.com/youshen2/MeloX/blob/0b5ee73a9d0adfc4e35620059c90db033efa0460/MeloX/Core/Lyrics/LyricVocalDurationEstimator.swift

import Foundation

enum LyricVocalDurationEstimator {
    /// LRC has no content-end timestamp. Keep its display duration intact for
    /// lyric highlighting while estimating a conservative sung-content tail
    /// for detecting a following instrumental gap.
    static func estimatedDuration(for text: String) -> TimeInterval {
        let visibleCharacterCount = text.filter { !$0.isWhitespace }.count
        return min(max(Double(visibleCharacterCount) * 0.32, 2), 8)
    }
}
