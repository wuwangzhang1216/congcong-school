import XCTest
import UserNotifications
import SwiftUI
@testable import ChinaTextbookStudy

final class NotificationWidgetTests: XCTestCase {
    private func time(_ day: Int, _ hour: Int, _ minute: Int = 0, calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }

    private func snapshot(studied: Bool = false, shields: Int = 0) -> StreakSnapshot {
        let last = PandaActivity.dayString(time(6, 10))
        return StreakSnapshot(schema: 1, streak: 9, effectiveStreak: 9, streakFreezes: shields,
                              studiedToday: studied, lastActiveDate: last, hearts: 5, dailyGoal: 50, todayXp: 55,
                              lastXpDate: last, savedAtDay: PandaActivity.dayString(time(studied ? 6 : 7, 12)))
    }

    func testEveningsAndMidnightsArePrecomputedOffline() {
        let moments = PandaWidgetMoment.timeline(from: time(7, 9), snapshot: snapshot())
        XCTAssertEqual(Array(moments.prefix(4).map(\.date)), [time(7, 9), time(7, 18), time(7, 21), time(7, 23)])
        XCTAssertEqual(Array(moments.prefix(4).map(\.greeting.mood)), [.happy, .tired, .longing, .pout])
        XCTAssertEqual(moments[4].state.streak, 0)
        XCTAssertEqual(moments.last?.greeting.mood, .sleeping)
        XCTAssertEqual(moments.last?.date, time(15, 0))
    }

    func testStudyingTodayStopsEveningNudgesAndKeepsTheAchievement() {
        let moments = PandaWidgetMoment.timeline(from: time(6, 12), snapshot: snapshot(studied: true))
        XCTAssertEqual(moments[0].greeting.mood, .proud)
        XCTAssertEqual(moments[0].state.todayXp, 55)
        XCTAssertEqual(moments[1].date, time(7, 0))
        XCTAssertEqual(moments[1].state.todayXp, 0)
        XCTAssertFalse(moments[1].state.studiedToday)
    }

    func testNewLearnerAndRepairedStreakDoNotHaveFalseUrgency() {
        XCTAssertEqual(PandaWidgetMoment(snapshot: nil, date: time(7, 23)).greeting.mood, .happy)
        var repaired = snapshot()
        repaired.pandaActivity = PandaActivity(day: "2026-02-10")
        XCTAssertEqual(PandaWidgetMoment(snapshot: repaired, date: time(7, 23)).greeting.mood, .sleeping)
    }

    func testVeryLateWidgetReloadKeepsEntriesSeparated() {
        for hour in [17, 20, 22, 23] {
            let entries = PandaWidgetMoment.timeline(from: time(7, hour, 59), snapshot: snapshot())
            for (a, b) in zip(entries, entries.dropFirst()) {
                XCTAssertGreaterThanOrEqual(b.date.timeIntervalSince(a.date), 300)
            }
            XCTAssertEqual(entries.last?.greeting.mood, .sleeping)
        }
    }

    @MainActor
    func testStudyReschedulesSevenDistinctRemindersBeginningTomorrow() {
        let plan = NotificationService.plan(snapshot: snapshot(studied: true), dueMistakes: 4,
                                             now: time(6, 10), hour: 20, minute: 30)
        XCTAssertEqual(plan.count, 7)
        XCTAssertEqual(Set(plan.map(\.id)).count, 7)
        XCTAssertEqual(plan.first?.date, time(7, 20, 30))
        XCTAssertTrue(plan[0].body.contains("9 天"))
        XCTAssertTrue(plan[1].body.contains("4 道题"))
        XCTAssertTrue(plan[6].body.contains("暂停"))
    }

    @MainActor
    func testLateScheduleQuotesOnlyAStreakThatCanStillContinue() {
        let due = time(7, 19, 59)
        let expired = NotificationService.plan(snapshot: snapshot(), dueMistakes: 0, now: due, hour: 20, minute: 0)
        let extended = NotificationService.plan(snapshot: snapshot(shields: 1), dueMistakes: 0, now: due, hour: 20, minute: 0)
        XCTAssertEqual(expired.first?.date, time(8, 20))
        XCTAssertFalse(expired[0].body.contains("连胜"))
        XCTAssertTrue(extended[0].body.contains("9 天"))
    }

    @MainActor
    func testDSTGapDoesNotShiftTheRestOfTheWeek() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let dates = NotificationService.fireDates(studiedToday: false, now: time(8, 0, calendar: calendar),
                                                  hour: 2, minute: 30, calendar: calendar)
        XCTAssertEqual(dates.count, 7)
        XCTAssertEqual(dates[0], time(8, 3, calendar: calendar))
        XCTAssertEqual(dates[1], time(9, 2, 30, calendar: calendar))
    }

    @MainActor
    func testAuthorizationDoesNotConfuseAnAppPreferenceWithSystemPermission() {
        typealias Status = NotificationService.ReminderStatus
        XCTAssertEqual(Status(authorization: .denied, alerts: .disabled), .blocked)
        XCTAssertFalse(Status(authorization: .notDetermined, alerts: .enabled).authorized)
        XCTAssertEqual(Status(authorization: .provisional, alerts: .disabled), .quiet)
        XCTAssertEqual(Status(authorization: .authorized, alerts: .disabled), .quiet)
        XCTAssertEqual(Status(authorization: .authorized, alerts: .enabled), .allowed)
    }

    @MainActor
    func testOnlyTappingAStudyReminderOpensLearning() {
        let tap = UNNotificationDefaultActionIdentifier
        XCTAssertTrue(NotificationService.opensLearning(identifier: "cstf.streak.reminder.3", action: tap))
        XCTAssertTrue(NotificationService.opensLearning(identifier: "cstf.streak.reminder", action: tap))
        XCTAssertFalse(NotificationService.opensLearning(identifier: "cstf.update.available", action: tap))
        XCTAssertFalse(NotificationService.opensLearning(identifier: "cstf.streak.reminder.3",
                                                         action: UNNotificationDismissActionIdentifier))
        XCTAssertEqual(PandaWidgetMoment.learningURL?.absoluteString, "cstf://streak")
    }
}

extension NotificationWidgetTests {
    func testPortraitUrgencyStartsAtEighteenAndResetsAtMidnight() {
        let live = snapshot(shields: 1)
        XCTAssertEqual(PandaWidgetMoment(snapshot: live, date: time(7, 17, 59)).portraitState, .pending)
        XCTAssertEqual(PandaWidgetMoment(snapshot: live, date: time(7, 18)).portraitState, .urgent)
        XCTAssertEqual(PandaWidgetMoment(snapshot: live, date: time(7, 23, 59)).portraitState, .urgent)
        XCTAssertEqual(PandaWidgetMoment(snapshot: live, date: time(8, 0)).portraitState, .pending)
    }

    func testPortraitCompletionTakesPriorityEvenWithoutAStreak() {
        var done = snapshot(studied: true)
        XCTAssertEqual(PandaWidgetMoment(snapshot: done, date: time(6, 18)).portraitState, .completed)
        done.streak = 0
        done.effectiveStreak = 0
        XCTAssertEqual(PandaWidgetMoment(snapshot: done, date: time(6, 23, 59)).portraitState, .completed)
        XCTAssertEqual(PandaWidgetMoment(snapshot: done, date: time(7, 0)).portraitState, .newDay)
    }

    func testPortraitNeverPressuresNewOrLapsedLearners() {
        for hour in [0, 17, 18, 23] {
            XCTAssertEqual(PandaWidgetMoment(snapshot: nil, date: time(8, hour)).portraitState, .newDay)
            XCTAssertEqual(PandaWidgetMoment(snapshot: snapshot(), date: time(8, hour)).portraitState, .newDay)
        }
    }

    func testPortraitTimelineUsesProjectedShieldCoverageAndStudyDay() {
        let entries = PandaWidgetMoment.timeline(from: time(6, 20), snapshot: snapshot(studied: true, shields: 1))
        XCTAssertEqual(entries.first?.portraitState, .completed)
        XCTAssertEqual(entries.first { $0.date == time(7, 0) }?.portraitState, .pending)
        XCTAssertEqual(entries.first { $0.date == time(8, 18) }?.portraitState, .urgent)
        XCTAssertEqual(entries.first { $0.date == time(9, 0) }?.portraitState, .newDay)
        XCTAssertTrue(entries.filter { $0.date >= time(9, 0) }.allSatisfy { $0.portraitState == .newDay })
    }
}

final class PandaWidgetRenderTests: XCTestCase {
    private func moment(_ streak: Int, gap: Int, hour: Int) throws -> PandaWidgetMoment {
        let calendar = Calendar.current
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 16, hour: hour)))
        let last = try XCTUnwrap(calendar.date(byAdding: .day, value: -gap, to: now))
        let day = streak == 0 && gap > 0 ? "" : PandaActivity.dayString(last)
        let snapshot = StreakSnapshot(
            schema: 1, streak: streak, effectiveStreak: gap <= 1 ? streak : 0, streakFreezes: 0,
            studiedToday: gap == 0, lastActiveDate: day, hearts: 5, dailyGoal: 50,
            todayXp: gap == 0 ? 50 : 0, lastXpDate: day, savedAtDay: PandaActivity.dayString(now),
            pandaActivity: PandaActivity(day: day)
        )
        return PandaWidgetMoment(snapshot: snapshot, date: now)
    }

    @MainActor
    private func row(_ title: String, _ moments: [PandaWidgetMoment], _ captions: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title3.bold())
            HStack(spacing: 16) {
                ForEach(moments.indices, id: \.self) { i in
                    VStack(spacing: 8) {
                        PandaWidgetFace(moment: moments[i], style: .portrait)
                            .frame(width: 162, height: 162)
                            .clipShape(.rect(cornerRadius: 26, style: .continuous))
                        Text(captions[i]).font(.body.weight(.medium))
                    }
                }
            }
        }
    }

    @MainActor
    func testPortraitStatesAndAllMoods() throws {
        let counts = [0, 1, 7, 99, 365, 1234]
        let gaps = [1, 2, 3, 4, 6, 8]
        let completed = try counts.map { try moment($0, gap: 0, hour: 12) }
        let pending = try counts.map { try moment($0, gap: 1, hour: 12) }
        let urgent = try counts.map { try moment($0, gap: 1, hour: 23) }
        let away = try gaps.map { try moment(1, gap: $0, hour: 12) }
        for i in counts.indices {
            XCTAssertEqual(completed[i].portraitState, .completed)
            XCTAssertEqual(pending[i].portraitState, counts[i] == 0 ? .newDay : .pending)
            XCTAssertEqual(urgent[i].portraitState, counts[i] == 0 ? .newDay : .urgent)
        }
        let all = completed + pending + urgent + away
        XCTAssertEqual(Set(all.map { $0.greeting.mood }), Set(PandaMood.allCases))
        let labels = counts.map { "\($0) 天" }
        for scheme in [ColorScheme.light, .dark] {
            let sheet = VStack(alignment: .leading, spacing: 24) {
                row("今天已学习", completed, labels)
                row("中午还没学习", pending, labels)
                row("深夜还没学习 · 0 天不催学", urgent, labels)
                row("距上次学习的天数", away, gaps.map { "\($0) 天前" })
            }
            .padding(24)
            .background(scheme == .light ? Color.white : Color.black)
            .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: sheet)
            renderer.scale = 3
            let png = try XCTUnwrap(renderer.uiImage?.pngData())
            let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
            attachment.name = scheme == .light ? "portrait-light" : "portrait-dark"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}
