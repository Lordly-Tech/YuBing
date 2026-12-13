import SwiftUI
import WidgetKit

private struct YuBingWidgetEntry: TimelineEntry {
    let date: Date
}

private struct YuBingWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> YuBingWidgetEntry { YuBingWidgetEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (YuBingWidgetEntry) -> Void) {
        completion(YuBingWidgetEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<YuBingWidgetEntry>) -> Void) {
        let entry = YuBingWidgetEntry(date: .now)
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(1800))))
    }
}

private struct MusicWidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .accessoryCircular {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "music.note")
                    .font(.title2)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Label("鱼饼音乐", systemImage: "waveform")
                    .font(.headline)
                Spacer(minLength: 0)
                Text("打开音乐")
                    .font(.title2.weight(.bold))
                Text("本地无损曲库")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .containerBackground(.background, for: .widget)
        }
    }
}

private struct MusicWidget: Widget {
    let kind = "YuBingMusicWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: YuBingWidgetProvider()) { _ in
            MusicWidgetView()
                .widgetURL(URL(string: "yubing://music"))
        }
        .configurationDisplayName("鱼饼音乐")
        .description("快速打开本地音乐曲库。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
        .containerBackgroundRemovable()
    }
}

@main
struct YuBingWidgetBundle: WidgetBundle {
    var body: some Widget {
        MusicWidget()
    }
}
