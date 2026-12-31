import SwiftUI

/// 本周（**日历周：周一 → 周日**，parity-6）每天的 XP 柱状图 + 周同比 —— 离线版
/// 排行榜：和上周的自己比。
///
/// 注意：柱子按周一 → 周日排列，「今天」可能落在任意一格（周三就在第 3 格），
/// 所以高亮一律按日期键比对 `Week.dateKey()`，**不能**用「最后一格」。
struct WeeklyReportCard: View {
    @ObservedObject var progressStore: ProgressStore

    @State private var showSkills = false
    @State private var selectedDay: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    private var days: [(date: String, xp: Int)] { progressStore.weekXPEntries() }
    /// 今天的日期键；柱子/星期标高亮用它比对。
    private var todayKey: String { Week.dateKey() }
    private var thisWeek: Int { progressStore.weeklyTotal() }
    private var lastWeek: Int { progressStore.weeklyTotal(endingDaysAgo: 7) }
    private var delta: Int { thisWeek - lastWeek }

    /// "2026-07-20" → 周一…周日
    private func weekdayLabel(_ iso: String) -> String {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return "" }
        var c = DateComponents(); c.year = parts[0]; c.month = parts[1]; c.day = parts[2]
        guard let d = Calendar.current.date(from: c) else { return "" }
        let idx = Calendar.current.component(.weekday, from: d)   // 1 = Sunday
        return ["日", "一", "二", "三", "四", "五", "六"][max(0, idx - 1)]
    }

    var body: some View {
        let week = days
        let peak = max(1, week.map(\.xp).max() ?? 0)
        let chosen = week.first(where: { $0.date == selectedDay }) ?? week.first(where: { $0.date == todayKey })
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                StudyIcon(.trophy, size: 30)
                Text("本周报告").duoFont(.subhead).foregroundStyle(DuoColors.ink)
                Spacer()
                deltaChip
            }

            if let chosen {
                HStack(spacing: 8) {
                    Text(chosen.date == todayKey ? "今天" : "周\(weekdayLabel(chosen.date))")
                        .duoFont(.caption, weight: .bold).foregroundStyle(DuoColors.linkInk)
                    Text(chosen.date > todayKey ? "还没到这一天" : "\(chosen.xp) XP")
                        .duoNumeral(.body).foregroundStyle(DuoColors.ink)
                        .contentTransition(.numericText())
                    Spacer()
                    Text("点柱子看每天的经验").duoFont(.micro).foregroundStyle(DuoColors.inkMuted)
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("report-day-total")
            }

            HStack(alignment: .bottom, spacing: 0) {
                ForEach(week, id: \.date) { day in
                    dayBar(day, selected: chosen?.date == day.date, peak: peak)
                }
            }
            let layout = typeSize >= .xxxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 14))
            layout {
                stat("本周", "\(thisWeek) XP", DuoColors.ink)
                stat("上周", "\(lastWeek) XP", DuoColors.inkMuted)
                stat("单日最高", "\(week.map(\.xp).max() ?? 0) XP", DuoColors.inkMuted)
            }
            Divider()
            Button { showSkills = true } label: {
                HStack {
                    Label("家长看学习趋势", systemImage:"chart.line.uptrend.xyaxis")
                    Spacer()
                    Image(systemName:"chevron.right")
                }.frame(minHeight:44).foregroundStyle(DuoColors.linkInk).duoFont(.subhead)
            }.buttonStyle(StudyPressStyle()).accessibilityIdentifier("skill-report")
            .sheet(isPresented:$showSkills) { SkillReport(store:progressStore) }
        }
        .padding(16)
        .background(DuoColors.surface, in: .rect(cornerRadius: Radius.card))
        .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(DuoColors.border, lineWidth: 2) }
    }

    private func dayBar(_ day: (date: String, xp: Int), selected: Bool, peak: Int) -> some View {
        let today = day.date == todayKey
        let future = day.date > todayKey
        let name = today ? "今天" : "周\(weekdayLabel(day.date))"
        let height = max(day.xp > 0 ? 6 : 0, 68 * CGFloat(day.xp) / CGFloat(peak))
        return Button {
            guard selectedDay != day.date else { return }
            HapticEngine.shared.tap()
            withAnimation(reduceMotion ? nil : Motion.reveal) { selectedDay = day.date }
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 7).fill(DuoColors.surfaceAlt)
                    RoundedRectangle(cornerRadius: 7)
                        .fill(selected ? DuoColors.secondary : DuoColors.primary)
                        .frame(height: height)
                }
                .opacity(future ? 0.42 : 1)
                .frame(maxWidth: 32, minHeight: 68, maxHeight: 68)
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 7)
                            .strokeBorder(DuoColors.linkInk, lineWidth: 2)
                    }
                }
                .padding(.horizontal, 3)
                Text(today ? "今" : weekdayLabel(day.date)).duoFont(.caption, weight: selected ? .heavy : .medium)
                    .foregroundStyle(selected ? DuoColors.linkInk : DuoColors.inkMuted)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(StudyPressStyle())
        .accessibilityLabel(name)
        .accessibilityValue(future ? "还没到这一天" : "\(day.xp) 经验")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("report-day-\(day.date)")
    }

    @ViewBuilder
    private var deltaChip: some View {
        if lastWeek == 0 && thisWeek == 0 {
            Text("本周还没开始").duoFont(.micro).foregroundStyle(DuoColors.inkMuted)
        } else if delta == 0 {
            Text("与上周持平").duoFont(.caption).foregroundStyle(DuoColors.inkMuted)
        } else {
            let up = delta > 0
            HStack(spacing: 3) {
                Image(systemName: up ? "arrow.up.right" : "arrow.down.right")
                    .font(.system(size: 10, weight: .heavy))
                Text("\(abs(delta)) XP").duoNumeral(.micro)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("比上周\(up ? "多" : "少") \(abs(delta)) 经验")
            .foregroundStyle(up ? DuoColors.successInk : DuoColors.ink)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background((up ? DuoColors.primary : DuoColors.fox).opacity(0.14), in: .capsule)
        }
    }

    private func stat(_ label: String, _ value: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).duoNumeral(.caption).foregroundStyle(tint)
            Text(label).duoFont(.micro).foregroundStyle(DuoColors.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
