import SwiftUI

struct AudioFormatTags: View {
    @Environment(\.colorScheme) private var scheme
    let details: TrackAudioDetails
    var onPlayer = false
    var showsSpecifications = false
    var service: String?

    private var dark: Bool { onPlayer || scheme == .dark }
    private var outline: Color { dark ? .white.opacity(0.76) : .black.opacity(0.56) }
    private var fill: Color {
        if details.quality == .hr {
            return dark ? Color(red: 1, green: 0.82, blue: 0.39) : Color(red: 0.69, green: 0.48, blue: 0.07)
        }
        return Color(white: dark ? 0.81 : 0.43)
    }

    private func outlinedTag(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(outline)
            .padding(.horizontal, 3)
            .frame(height: 14)
            .overlay { RoundedRectangle(cornerRadius: 2).strokeBorder(outline.opacity(0.8), lineWidth: 0.65) }
    }

    var body: some View {
        HStack(spacing: 3) {
            if !details.format.isEmpty {
                outlinedTag(details.format.uppercased())
            }
            if let quality = details.quality {
                Text(verbatim: quality.rawValue)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(dark ? Color.black : Color.white)
                    .padding(.horizontal, 3)
                    .frame(height: 13)
                    .background(fill, in: .rect(cornerRadius: 2))
            }
            if showsSpecifications, let info = details.info {
                if let depth = info.bitDepth, depth > 0 {
                    outlinedTag("\(depth)bit")
                }
                if let rate = info.sampleRate, rate > 0 {
                    let divisor = rate >= 1_000_000 ? 1_000_000 : 1_000
                    let unit = rate >= 1_000_000 ? "MHz" : "kHz"
                    outlinedTag("\(Decimal(rate) / Decimal(divisor))\(unit)")
                }
            }
            if let service {
                Label { Text(verbatim: service) } icon: { Image(systemName: "cloud") }
                    .labelStyle(.titleAndIcon)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(outline)
                    .padding(.leading, 3)
                    .layoutPriority(-1)
            }
        }
        .lineLimit(1)
        .fixedSize(horizontal: !showsSpecifications, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ui.offline.audio_format")
        .accessibilityValue([details.accessibilityText, service].compactMap { $0 }.joined(separator: ", "))
    }
}

struct TrackSubtitle: View {
    @Environment(LibraryStore.self) private var library
    let song: Song
    let text: String
    var onPlayer = false

    var body: some View {
        let details = library.audioDetails(for: song.id)
        HStack(spacing: 5) {
            if !text.isEmpty {
                Text(verbatim: text)
                    .lineLimit(1)
            }
            if let details {
                AudioFormatTags(details: details, onPlayer: onPlayer)
                    .layoutPriority(1)
            }
        }
        .task(id: song.id) {
            if details?.info?.isLossless == nil && LocalMusicLibrary.identifiers.contains(song.id) {
                await library.fillMissingAudioInfo(for: song.id)
            }
        }
    }
}
