import SwiftUI

struct AudioFormatTags: View {
    let format: String?
    let info: LocalAudioInfo?
    var service: String?
    var inLibrary = false

    private var tags: [String] {
        let rate = info?.sampleRate.map { value in
            let unit = value >= 1_000_000 ? "MHz" : "kHz"
            let divisor = value >= 1_000_000 ? 1_000_000 : 1_000
            return "\(Decimal(value) / Decimal(divisor))\(unit)"
        }
        let depth = info?.bitDepth.map { "\($0)bit" }
        return [format?.uppercased(), rate, depth, service].compactMap { $0 }.filter { !$0.isEmpty }
    }

    private var tint: Color {
        if inLibrary { return Color("AccentColor") }
        return info?.isHiRes == true ? Color(red: 1, green: 0.82, blue: 0.39) : .white.opacity(0.69)
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(tags.enumerated()), id: \.offset) { _, text in
                Text(verbatim: text)
                    .padding(.horizontal, 3)
                    .padding(.vertical, 1)
                    .overlay { RoundedRectangle(cornerRadius: 2).strokeBorder(tint, lineWidth: 0.75) }
            }
            if service != nil { Image(systemName: "cloud") }
        }
        .font(.system(size: 10, weight: .semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.72)
        .foregroundStyle(tint)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ui.offline.audio_format")
        .accessibilityValue(((info?.isHiRes == true ? ["Hi-Res"] : []) + tags).joined(separator: ", "))
    }
}
