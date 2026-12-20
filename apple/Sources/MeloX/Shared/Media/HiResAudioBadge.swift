import SwiftUI

struct HiResAudioBadge: View {
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 3 : 4) {
            Image(systemName: "seal.fill")
                .font(.system(size: compact ? 9 : 11, weight: .bold))
            Text("Hi-Res")
                .font(.system(size: compact ? 9 : 11, weight: .heavy, design: .rounded))
        }
        .foregroundStyle(Color(red: 0.31, green: 0.20, blue: 0.02))
        .padding(.horizontal, compact ? 5 : 7)
        .padding(.vertical, compact ? 2 : 4)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 1.00, green: 0.89, blue: 0.49),
                    Color(red: 0.93, green: 0.68, blue: 0.16)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: Capsule()
        )
        .accessibilityLabel("Hi-Res")
    }
}
