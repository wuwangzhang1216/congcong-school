import Foundation
import SwiftUI

enum PandaMood: String, CaseIterable {
    case happy = "Happy", excited = "Excited", proud = "Proud", tired = "Tired"
    case longing = "Longing", pout = "Pout", sad = "Sad", sleeping = "Sleeping"

    var title: String {
        switch self {
        case .happy: "开心"
        case .excited: "兴奋"
        case .proud: "得意"
        case .tired: "疲惫"
        case .longing: "委屈"
        case .pout: "生气"
        case .sad: "沮丧"
        case .sleeping: "睡着"
        }
    }

    var imageName: String { "Mood" + rawValue }
    var alternateIconName: String? { self == .happy ? nil : "AppIcon" + rawValue }
}

struct PandaGreeting: Equatable {
    let mood: PandaMood
    let message: String
}

/// Keep the real study day distinct from the date moved by a streak repair.
/// Older saves and widget snapshots fall back to lastActiveDate.
struct PandaActivity: Codable, Hashable {
    var day: String
    var reunion = false

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayString(_ date: Date) -> String { formatter.string(from: date) }

    static func gap(from day: String, to date: Date) -> Int? {
        guard !day.isEmpty, let last = formatter.date(from: day), dayString(last) == day else { return nil }
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: last),
                                       to: calendar.startOfDay(for: date)).day
    }

    func studying(on date: Date) -> Self {
        let today = Self.dayString(date)
        guard day != today else { return self }
        return Self(day: today, reunion: (Self.gap(from: day, to: date) ?? 0) >= 4)
    }

    func greeting(streak: Int, at date: Date = .now) -> PandaGreeting {
        // Yesterday's learner hasn't missed a full day yet.
        guard let gap = Self.gap(from: day, to: date), gap >= 0 else {
            return .init(mood: .happy, message: "很高兴认识你！")
        }
        switch gap {
        case 0 where reunion: return .init(mood: .excited, message: "欢迎回来，一起学吧！")
        case 0 where streak >= 7: return .init(mood: .proud, message: "我们太厉害啦！")
        case 0: return .init(mood: .excited, message: "今天的你真棒！")
        case 1: return .init(mood: .happy, message: "今天也一起学吧！")
        case 2: return .init(mood: .tired, message: "哈欠…来醒醒神！")
        case 3: return .init(mood: .longing, message: "有点想你啦。")
        case 4...5: return .init(mood: .pout, message: "哼，不怕难题！")
        case 6...7: return .init(mood: .sad, message: "好想和你一起学。")
        default: return .init(mood: .sleeping, message: "呼噜…等你叫醒我")
        }
    }
}

struct PandaPortrait: View {
    let mood: PandaMood
    let size: CGFloat

    var body: some View {
        Image(mood.imageName)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: size * 0.23, style: .continuous))
            .accessibilityLabel("聪聪，\(mood.title)")
    }
}
