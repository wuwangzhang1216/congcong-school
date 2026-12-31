import WidgetKit
import SwiftUI

enum SnapshotStore {
    static func load() -> StreakSnapshot? {
        guard let container = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: StreakSnapshot.appGroupId)
        else { return nil }
        let url = container.appendingPathComponent(StreakSnapshot.filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(StreakSnapshot.self, from: data)
    }
}

struct StreakEntry: TimelineEntry {
    let moment: PandaWidgetMoment
    var date: Date { moment.date }
}

struct StreakProvider: TimelineProvider {
    func placeholder(in context: Context) -> StreakEntry {
        let now = Date()
        let today = PandaActivity.dayString(now)
        let example = StreakSnapshot(schema: 1, streak: 7, effectiveStreak: 7, streakFreezes: 2,
                                     studiedToday: true, lastActiveDate: today, hearts: 5,
                                     dailyGoal: 50, todayXp: 60, lastXpDate: today, savedAtDay: today)
        return StreakEntry(moment: PandaWidgetMoment(snapshot: example, date: now))
    }

    func getSnapshot(in context: Context, completion: @escaping (StreakEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context)
                   : StreakEntry(moment: PandaWidgetMoment(snapshot: SnapshotStore.load(), date: Date())))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StreakEntry>) -> Void) {
        let entries = PandaWidgetMoment.timeline(from: Date(), snapshot: SnapshotStore.load()).map(StreakEntry.init)
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct StreakWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StreakEntry
    private var state: StreakDisplay { entry.moment.state }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: -3) {
                        Image(systemName: state.studiedToday ? "flame.fill" : "flame")
                            .font(.system(size: 13, weight: .bold)).widgetAccentable()
                        Text("\(state.streak)").font(.system(size: 20, weight: .heavy, design: .rounded))
                            .minimumScaleFactor(0.6).lineLimit(1)
                    }
                }
            case .accessoryInline:
                Label(state.studiedToday ? "今天已学 · 连胜 \(state.streak) 天" : entry.moment.greeting.message,
                      systemImage: state.studiedToday ? "flame.fill" : "book")
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 3) {
                    Label("连胜 \(state.streak) 天", systemImage: state.studiedToday ? "flame.fill" : "flame")
                        .font(.headline).widgetAccentable()
                    Text(entry.moment.greeting.message).font(.subheadline).lineLimit(1).minimumScaleFactor(0.75)
                }.frame(maxWidth: .infinity, alignment: .leading)
            case .systemMedium: PandaWidgetFace(moment: entry.moment, style: .medium)
            case .systemLarge: PandaWidgetFace(moment: entry.moment, style: .large)
            default: PandaWidgetFace(moment: entry.moment, style: .small)
            }
        }
        .widgetURL(PandaWidgetMoment.learningURL)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.moment.accessibilityText)
        .accessibilityHint("继续学习")
    }
}

struct StreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PandaWidgetMoment.progressKind, provider: StreakProvider()) { entry in
            StreakWidgetEntryView(entry: entry)
                .containerBackground(for: .widget) { Color(uiColor: .systemBackground) }
        }
        .configurationDisplayName("聪聪的心情")
        .description("跟着学习进度换表情，点一下就能继续学习。")
        .contentMarginsDisabled()
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct PandaPortraitWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PandaWidgetMoment.portraitKind, provider: StreakProvider()) { entry in
            PandaWidgetFace(moment: entry.moment, style: .portrait)
                .widgetURL(PandaWidgetMoment.learningURL)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("聪聪大头照")
        .description("看火焰旁的连胜天数，今天学过就有绿勾。背景随学习状态变色，轻点继续学习。")
        .contentMarginsDisabled()
        .supportedFamilies([.systemSmall])
    }
}

@main
struct StreakWidgetBundle: WidgetBundle {
    var body: some Widget {
        StreakWidget()
        PandaPortraitWidget()
    }
}
