import SwiftUI
import WidgetKit

/// Both the extension and the in-app guide use the same activity snapshot and faces.
struct PandaWidgetMoment {
    static let progressKind = "ChinaTextbookStudyStreakWidget"
    static let portraitKind = "ChinaTextbookStudyPandaWidget"
    static let learningURL = URL(string: "cstf://streak")

    let date: Date
    let state: StreakDisplay
    let greeting: PandaGreeting

    init(snapshot: StreakSnapshot?, date: Date) {
        self.date = date
        let display = StreakDisplay(snapshot: snapshot, date: date)
        state = display
        // A new learner, a completed day and a long absence have their own greetings.
        // Never report that a streak can be extended after its shields have expired.
        guard !display.studiedToday, display.streak > 0,
              [.happy, .tired, .longing, .pout].contains(display.greeting.mood),
              let last = snapshot?.pandaActivity?.day ?? snapshot?.lastActiveDate,
              let gap = PandaActivity.gap(from: last, to: date), gap > 0 else {
            greeting = display.greeting
            return
        }
        let hour = Calendar.current.component(.hour, from: date)
        switch hour {
        case 23:
            greeting = .init(mood: .pout, message: "今天还有一点时间！")
        case 21...22:
            greeting = .init(mood: display.greeting.mood == .pout ? .pout : .longing, message: "睡前来学一节吧")
        case 18...20:
            greeting = .init(mood: display.greeting.mood == .happy ? .tired : display.greeting.mood,
                             message: "今晚一起学一会儿？")
        default:
            greeting = display.greeting
        }
    }

    /// Publish predictable transitions ahead of time so WidgetKit can display them
    /// even when the app is closed. Coalesce unchanged evening entries, and avoid
    /// requesting two refreshes within five minutes after opening the app.
    static func timeline(from now: Date, snapshot: StreakSnapshot?) -> [Self] {
        let calendar = Calendar.current
        let days = StreakDisplay.timelineDates(from: now)
        var entries = [Self(snapshot: snapshot, date: now)]
        for (index, day) in days.enumerated() {
            if index > 0 {
                let midnight = max(day, now.addingTimeInterval(300))
                entries.append(Self(snapshot: snapshot, date: midnight))
            }
            guard index < days.count - 1 else { break }
            for hour in [18, 21, 23] {
                guard let time = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day),
                      time > now, let previous = entries.last else { continue }
                let moment = Self(snapshot: snapshot, date: max(time, previous.date.addingTimeInterval(300)))
                if previous.greeting != moment.greeting { entries.append(moment) }
            }
        }
        return entries
    }

    var accessibilityText: String {
        let progress = state.studiedToday ? "今天已学习" : "今天还没学习"
        return "聪聪，\(greeting.mood.title)。\(greeting.message) 连胜\(state.streak)天，\(progress)。今天获得\(state.todayXp)点经验，目标\(state.dailyGoal)点。"
    }
}

struct PandaWidgetFace: View {
    enum Style { case portrait, small, medium, large }
    let moment: PandaWidgetMoment
    let style: Style
    private var state: StreakDisplay { moment.state }

    var body: some View {
        Group {
            switch style {
            case .portrait: StreakPortrait(moment: moment)
            case .small: small
            case .medium: medium
            case .large: large
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(style == .portrait ? moment.portraitLabel : moment.accessibilityText)
        .accessibilityHint("继续学习")
    }

    @ViewBuilder private var portrait: some View {
        let image = Image(moment.greeting.mood.imageName).resizable()
        if #available(iOS 18, *) {
            image.widgetAccentedRenderingMode(.fullColor)
        } else {
            image
        }
    }

    private var flame: some View {
        Image(systemName: state.studiedToday ? "flame.fill" : "flame")
            .foregroundStyle(state.studiedToday ? Color.orange : .secondary)
            .widgetAccentable()
    }

    private var greeting: some View {
        Text(moment.greeting.message)
            .font(.system(size: 17, weight: .heavy, design: .rounded))
            .lineLimit(2).minimumScaleFactor(0.78)
    }

    private var small: some View {
        VStack(spacing: 9) {
            HStack(spacing: 6) {
                portrait.scaledToFit().clipShape(.rect(cornerRadius: 17, style: .continuous))
                VStack(spacing: 0) {
                    flame.font(.system(size: 17, weight: .bold))
                    Text("\(state.streak)").font(.system(size: 27, weight: .heavy, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.46).contentTransition(.numericText())
                    Text("连胜").font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(width: 42)
            }
            Text(moment.greeting.message).font(.system(size: 14, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.76)
        }
        .padding(12)
    }

    @ViewBuilder private var goal: some View {
        ProgressView(value: min(Double(state.todayXp), Double(state.dailyGoal)), total: Double(state.dailyGoal))
            .tint(state.studiedToday ? .green : .cyan)
            .widgetAccentable()
        Text("今日经验  \(state.todayXp) / \(state.dailyGoal)")
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(.secondary)
    }

    private var streak: some View {
        HStack(spacing: 4) {
            flame
            Text("连胜 \(state.streak) 天").font(.system(size: 15, weight: .bold))
        }
        .lineLimit(1).minimumScaleFactor(0.7)
    }

    private var medium: some View {
        HStack(spacing: 14) {
            portrait.scaledToFit().frame(maxWidth: 112)
                .clipShape(.rect(cornerRadius: 24, style: .continuous))
            VStack(alignment: .leading, spacing: 7) {
                streak
                greeting
                goal
            }
        }.padding(16)
    }

    private var large: some View {
        VStack(spacing: 12) {
            HStack {
                streak
                Spacer()
                if state.studiedToday {
                    Label("今天已学", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .bold)).foregroundStyle(.secondary)
                }
            }
            portrait.scaledToFit().clipShape(.rect(cornerRadius: 36, style: .continuous))
            greeting
            goal
        }
        .padding(20)
    }
}

extension PandaWidgetMoment {
    var portraitLabel: String {
        let today = state.studiedToday ? "今天已学习" : "今天还没学习"
        return "聪聪，\(greeting.mood.title)。连胜 \(state.streak) 天，\(today)。"
    }

    enum PortraitState: Equatable {
        case newDay, pending, urgent, completed
    }

    /// Evaluate at the timeline entry's date, including projected days when
    /// the activity recorded in the saved snapshot may have expired.
    var portraitState: PortraitState {
        if state.studiedToday { return .completed }
        guard state.streak > 0 else { return .newDay }
        return Calendar.current.component(.hour, from: date) >= 18 ? .urgent : .pending
    }
}
