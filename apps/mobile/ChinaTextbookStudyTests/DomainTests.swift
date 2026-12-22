import XCTest
import UIKit
@testable import ChinaTextbookStudy

private func q(
    type: QuestionType,
    answer: String,
    options: [String] = []
) -> Question {
    Question(
        id: 1,
        type: type,
        score: 10,
        difficulty: 1,
        knowledgePoint: "test",
        question: "q",
        options: options,
        answer: answer,
        explanation: "",
        audio: nil
    )
}

// MARK: - Grade

final class GradeTests: XCTestCase {
    func testTrueFalseTolerantSynonyms() {
        let qq = q(type: .trueFalse, answer: "对")
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: "对"))
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: "正确"))
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: "true"))
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: "✓"))
        XCTAssertFalse(Grade.gradeAnswer(question: qq, userAnswer: "错"))
        XCTAssertFalse(Grade.gradeAnswer(question: qq, userAnswer: "no"))
    }

    func testChoiceLetterAndContent() {
        let qq = q(type: .choice, answer: "B",
                   options: ["A. 苹果", "B. 香蕉", "C. 樱桃", "D. 西瓜"])
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: "B"))
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: "b"))
        XCTAssertFalse(Grade.gradeAnswer(question: qq, userAnswer: "A"))
    }

    func testChoiceWithContentAnswer() {
        // answer is the option text, not a letter
        let qq = q(type: .choice, answer: "香蕉",
                   options: ["A. 苹果", "B. 香蕉", "C. 樱桃", "D. 西瓜"])
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: "B"))
    }

    func testIssue2DoesNotTreatAnswerTextAsFirstLetter() {
        for text in ["a < b", "apple", "cat", "dog", "a"] {
            let qq = q(type: .choice, answer: text,
                       options: ["other", text, "none", "last"])
            XCTAssertEqual(Grade.correctChoiceLetter(question: qq), "B")
            XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: "B"))
            XCTAssertFalse(Grade.gradeAnswer(question: qq, userAnswer: "A"))
            XCTAssertFalse(Grade.gradeAnswer(question: qq, userAnswer: "banana"))
        }
    }

    func testFillBlankNumeric() {
        let qq = q(type: .fillBlank, answer: "12")
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: "12"))
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: " 12 "))
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: "012"))
        XCTAssertFalse(Grade.gradeAnswer(question: qq, userAnswer: "13"))
    }

    func testFillBlankText() {
        let qq = q(type: .fillBlankText, answer: "你好")
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: "你好"))
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: " 你好 "))
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: "你好。"))
        XCTAssertFalse(Grade.gradeAnswer(question: qq, userAnswer: "再见"))
    }

    func testWordOrder() {
        let qq = q(type: .wordOrder, answer: "我,爱,学习")
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: "我,爱,学习"))
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: "我，爱，学习"))
        XCTAssertFalse(Grade.gradeAnswer(question: qq, userAnswer: "我,学习,爱"))
    }

    func testMatchingOrderInsensitive() {
        let qq = q(type: .matching, answer: "A-1,B-2,C-3,D-4")
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: "A-1,B-2,C-3,D-4"))
        XCTAssertTrue(Grade.gradeAnswer(question: qq, userAnswer: "D-4,A-1,C-3,B-2"))
        XCTAssertFalse(Grade.gradeAnswer(question: qq, userAnswer: "A-2,B-1,C-3,D-4"))
    }

    func testEmptyAnswerFails() {
        let qq = q(type: .fillBlank, answer: "5")
        XCTAssertFalse(Grade.gradeAnswer(question: qq, userAnswer: ""))
        XCTAssertFalse(Grade.gradeAnswer(question: qq, userAnswer: "   "))
    }
}

// MARK: - SRS

final class SRSTests: XCTestCase {
    private func makeEntry(box: Int? = 1) -> MistakeEntry {
        MistakeEntry(
            lessonId: "L1",
            lessonTitle: "test",
            question: q(type: .choice, answer: "A"),
            addedAt: SRS.isoFormatter.string(from: Date()),
            box: box,
            correctCount: 0,
            lastReviewedAt: nil,
            nextReviewDate: SRS.todayString()
        )
    }

    func testCorrectAnswerPromotesBox() {
        let now = Date()
        let updated = SRS.review(entry: makeEntry(box: 1), isCorrect: true, now: now)
        XCTAssertEqual(updated.box, 2)
        XCTAssertEqual(updated.correctCount, 1)
        XCTAssertEqual(updated.nextReviewDate, SRS.dateString(daysFromNow: 1, now: now))
        XCTAssertNotNil(updated.lastReviewedAt)
    }

    func testWrongAnswerResetsToBoxOne() {
        let now = Date()
        let updated = SRS.review(entry: makeEntry(box: 3), isCorrect: false, now: now)
        XCTAssertEqual(updated.box, 1)
        XCTAssertEqual(updated.correctCount, 0)
        XCTAssertEqual(updated.nextReviewDate, SRS.todayString(now: now))
    }

    func testBoxThreeStaysAtThreeAndPushes7Days() {
        let now = Date()
        let updated = SRS.review(entry: makeEntry(box: 3), isCorrect: true, now: now)
        XCTAssertEqual(updated.box, 3)
        XCTAssertEqual(updated.nextReviewDate, SRS.dateString(daysFromNow: 7, now: now))
    }

    func testDueEntriesSortByBoxThenDate() {
        let entries = [
            MistakeEntry(lessonId: "B", lessonTitle: nil, question: q(type: .choice, answer: "A"),
                         addedAt: "2026-01-02T00:00:00Z", box: 2, correctCount: 1,
                         lastReviewedAt: "2026-01-02T00:00:00Z", nextReviewDate: "2025-01-01"),
            MistakeEntry(lessonId: "A", lessonTitle: nil, question: q(type: .choice, answer: "A"),
                         addedAt: "2026-01-01T00:00:00Z", box: 1, correctCount: 0,
                         lastReviewedAt: nil, nextReviewDate: "2025-01-01"),
            MistakeEntry(lessonId: "C", lessonTitle: nil, question: q(type: .choice, answer: "A"),
                         addedAt: "2026-01-03T00:00:00Z", box: 1, correctCount: 0,
                         lastReviewedAt: "2026-01-03T00:00:00Z", nextReviewDate: nil),
        ]
        let due = SRS.dueEntries(entries)
        XCTAssertEqual(due.map(\.lessonId), ["A", "C", "B"])
    }
}

// MARK: - Achievements

final class AchievementsTests: XCTestCase {
    func testEmptySnapshotUnlocksNothing() {
        let snap = AchievementProgressSnapshot(
            xp: 0, streak: 0, lifetimeGems: 0,
            completedLessonCount: 0, perfectedLessonCount: 0,
            ownedCosmeticCount: 3, reviewedMistakeCount: 0
        )
        XCTAssertEqual(Achievements.unlockedIds(for: snap), [])
    }

    func testFirstLessonUnlocks() {
        let snap = AchievementProgressSnapshot(
            xp: 0, streak: 0, lifetimeGems: 0,
            completedLessonCount: 1, perfectedLessonCount: 0,
            ownedCosmeticCount: 3, reviewedMistakeCount: 0
        )
        XCTAssertTrue(Achievements.unlockedIds(for: snap).contains("first-lesson"))
    }

    func testNewlyUnlockedDiff() {
        let before = AchievementProgressSnapshot(xp: 99, streak: 2, lifetimeGems: 0,
                                                  completedLessonCount: 9, perfectedLessonCount: 0,
                                                  ownedCosmeticCount: 3, reviewedMistakeCount: 0)
        let after = AchievementProgressSnapshot(xp: 110, streak: 3, lifetimeGems: 0,
                                                 completedLessonCount: 10, perfectedLessonCount: 0,
                                                 ownedCosmeticCount: 3, reviewedMistakeCount: 0)
        let newly = Set(Achievements.newlyUnlocked(before: before, after: after).map(\.id))
        XCTAssertTrue(newly.contains("ten-lessons"))
        XCTAssertTrue(newly.contains("xp-100"))
        XCTAssertTrue(newly.contains("streak-3"))
        XCTAssertFalse(newly.contains("first-lesson")) // already unlocked before
    }
}

// MARK: - Chest

final class ChestTests: XCTestCase {
    private func lessons(unitNumber: Int, count: Int) -> [PathLessonMeta] {
        (0..<count).map { i in
            PathLessonMeta(
                id: "u\(unitNumber)-l\(i)",
                title: "L\(i)",
                unitNumber: unitNumber,
                unitTitle: "U\(unitNumber)",
                kpIndex: i,
                kpTotal: count,
                questionCount: 5
            )
        }
    }

    func testSlotsEveryFiveLessonsWithinUnit() {
        let ls = lessons(unitNumber: 1, count: 13)
        let slots = Chest.slots(bookId: "g1up", lessons: ls)
        XCTAssertEqual(slots.count, 2)
        XCTAssertEqual(slots[0].afterLessonId, "u1-l4")  // 5th lesson (index 4)
        XCTAssertEqual(slots[1].afterLessonId, "u1-l9")  // 10th lesson
        XCTAssertEqual(slots[0].id, "g1up-u1-chest-0")
        XCTAssertEqual(slots[1].id, "g1up-u1-chest-1")
    }

    func testSlotsResetCounterPerUnit() {
        let ls = lessons(unitNumber: 1, count: 5) + lessons(unitNumber: 2, count: 5)
        let slots = Chest.slots(bookId: "g1up", lessons: ls)
        XCTAssertEqual(slots.count, 2)
        XCTAssertEqual(slots[0].unitNumber, 1)
        XCTAssertEqual(slots[1].unitNumber, 2)
    }

    func testRollRewardTiersWithSeededRNG() {
        // Hammer the roll with a deterministic seed to verify all 3 tiers reachable
        // and gem ranges are sane. Apple's SystemRandomNumberGenerator is fine — we
        // just check ranges over many rolls.
        var commonHits = 0, rareHits = 0, epicHits = 0
        for _ in 0..<2000 {
            let r = Chest.rollReward()
            switch r.tier {
            case .common:
                XCTAssertTrue((10...20).contains(r.gems), "common gems out of range: \(r.gems)")
                commonHits += 1
            case .rare:
                XCTAssertTrue((21...30).contains(r.gems), "rare gems out of range: \(r.gems)")
                rareHits += 1
            case .epic:
                XCTAssertTrue((40...50).contains(r.gems), "epic gems out of range: \(r.gems)")
                epicHits += 1
            }
        }
        XCTAssertGreaterThan(commonHits, 0)
        XCTAssertGreaterThan(rareHits, 0)
        XCTAssertGreaterThan(epicHits, 0)
    }
}

// MARK: - MascotTriggers

final class MascotTriggersTests: XCTestCase {
    private func ctx(
        isCorrect: Bool = true,
        isPerfect: Bool = false,
        attempts: Int = 1,
        hearts: Int = 5,
        combo: Int = 0,
        index: Int = 0,
        total: Int = 5
    ) -> MascotTriggerContext {
        MascotTriggerContext(
            isCorrect: isCorrect,
            isPerfectSession: isPerfect,
            attemptCount: attempts,
            remainingHearts: hearts,
            combo: combo,
            maxCombo: combo,
            index: index,
            total: total,
            totalCorrectInSession: 0
        )
    }

    func testProudOnPerfectFinish() {
        let mood = MascotTriggers.decideMood(ctx(isPerfect: true, index: 4, total: 5))
        XCTAssertEqual(mood, .proud)
    }

    func testCheerOnHighCombo() {
        let mood = MascotTriggers.decideMood(ctx(combo: 5))
        XCTAssertEqual(mood, .cheer)
    }

    func testEmbarrassedOnLastHeartWrong() {
        let mood = MascotTriggers.decideMood(ctx(isCorrect: false, hearts: 1))
        XCTAssertEqual(mood, .embarrassed)
    }

    func testThinkOnFirstWrong() {
        let mood = MascotTriggers.decideMood(ctx(isCorrect: false, hearts: 5))
        XCTAssertEqual(mood, .think)
    }

    func testReactionLevelupOnComboMilestones() {
        XCTAssertEqual(MascotTriggers.decideReaction(ctx(combo: 3)), .levelup)
        XCTAssertEqual(MascotTriggers.decideReaction(ctx(combo: 5)), .levelup)
        XCTAssertEqual(MascotTriggers.decideReaction(ctx(combo: 10)), .levelup)
        XCTAssertEqual(MascotTriggers.decideReaction(ctx(combo: 4)), .correct)
        XCTAssertEqual(MascotTriggers.decideReaction(ctx(isCorrect: false)), .wrong)
    }

    func testToneMapping() {
        XCTAssertEqual(MascotTriggers.tone(for: .happy), .primary)
        XCTAssertEqual(MascotTriggers.tone(for: .sad), .danger)
        XCTAssertEqual(MascotTriggers.tone(for: .think), .neutral)
    }
}

// MARK: - Subjects

final class SubjectsTests: XCTestCase {
    func testResolveDefaultsToMath() {
        let book = Book(
            id: "g1up", grade: 1, semester: "up", subject: nil,
            gradeName: "一", semesterName: "上", subjectName: nil,
            textbookName: "一上", fullName: "数学一上",
            unitsCount: 1, lessonsCount: 1, hasPassages: nil, hasStories: nil
        )
        XCTAssertEqual(Subjects.resolve(book: book).id, .math)
    }

    func testEverySubjectHasConfig() {
        for id in SubjectId.allCases {
            XCTAssertNotNil(Subjects.all[id], "missing config for \(id)")
        }
    }
}

// MARK: - Cosmetics

final class CosmeticsTests: XCTestCase {
    func testEveryOutfitHasDedicatedArtworkForEveryPose() throws {
        var registered = Set<String>()
        for skin in Cosmetics.mascotSkins {
            for pose in MascotPose.allCases {
                let name = pose.artwork(skin: skin.id)
                XCTAssertTrue(registered.insert(name).inserted, "Shared artwork for \(skin.id), \(pose)")
                let image = try XCTUnwrap(UIImage(named: name)?.cgImage, name)
                XCTAssertGreaterThanOrEqual(image.height, 600, name)
                XCTAssertGreaterThanOrEqual(image.width, 400, name)
                XCTAssertLessThan(image.width, image.height * 11 / 10, "Expected an individual pose")
            }
        }
    }

    func testUnknownOrMissingOutfitFallsBackToMatchingOriginalPose() {
        XCTAssertEqual(MascotPose(mood: .happy).artwork(skin: "skin_future"), "PandaWave")
        XCTAssertEqual(MascotPose(mood: .embarrassed).artwork(skin: ""), "PandaOops")
        XCTAssertEqual(MascotPose(mood: .proud).artwork(skin: "theme_ocean"), "PandaCheer")
    }


    func testStartersHaveZeroCost() {
        for c in Cosmetics.starters {
            XCTAssertEqual(c.cost, 0, "\(c.id) is starter but costs \(c.cost)")
        }
    }

    func testDefaultEquippedExist() {
        XCTAssertNotNil(Cosmetics.item(id: Cosmetics.defaultEquipped.mascotSkin))
        XCTAssertNotNil(Cosmetics.item(id: Cosmetics.defaultEquipped.uiTheme))
        XCTAssertNotNil(Cosmetics.item(id: Cosmetics.defaultEquipped.lessonBackdrop))
    }

    func testItemsByTypeMatchLayer() {
        XCTAssertEqual(Cosmetics.items(of: .mascotSkin).count, Cosmetics.mascotSkins.count)
        XCTAssertEqual(Cosmetics.items(of: .uiTheme).count, Cosmetics.uiThemes.count)
        XCTAssertEqual(Cosmetics.items(of: .lessonBackdrop).count, Cosmetics.lessonBackdrops.count)
    }
}

final class MascotMotionTests: XCTestCase {
    func testRigCoversEntireCurrentCatalog() {
        let outfits = Cosmetics.mascotSkins.filter { !$0.starter }
        XCTAssertEqual(Set(outfits.map(\.id)), Set(MascotRig.outfits.keys))
        for rig in [MascotRig.original] + Array(MascotRig.outfits.values) {
            for eyes in [rig.wave, rig.think] {
                XCTAssertGreaterThan(eyes.right.x - eyes.left.x, eyes.radius * 2)
                XCTAssertGreaterThan(eyes.left.y, eyes.radius)
            }
            XCTAssertLessThan(rig.arm.palm.x, rig.arm.shoulder.x)
            XCTAssertLessThan(rig.arm.palm.y, rig.arm.shoulder.y)
        }
    }

    func testActionsSettleAndStayInBounds() {
        for action in MascotAction.allCases {
            for t in [0.0, 1.0] {
                let sample = MascotMotionSample(action: action, progress: t)
                XCTAssertEqual(sample.eyelid, 0)
                XCTAssertEqual(sample.armAngle, 0, accuracy: 0.001)
                XCTAssertEqual(sample.lift, 0, accuracy: 0.001)
                XCTAssertEqual(sample.tilt, 0, accuracy: 0.001)
            }
            for step in 0...100 {
                let sample = MascotMotionSample(action: action, progress: Double(step) / 100)
                XCTAssertTrue((0...1).contains(sample.eyelid))
                XCTAssertTrue((-30...0).contains(sample.armAngle))
                XCTAssertLessThanOrEqual(abs(sample.lift), 0.15)
            }
        }
    }

    func testBlinkAndWaveAreIndependentAndVerdictsHaveTheirOwnPoses() {
        let blink = MascotMotionSample(action: .blink, progress: 0.45)
        XCTAssertEqual(blink.eyelid, 1)
        XCTAssertEqual(blink.armAngle, 0)
        XCTAssertEqual(blink.pose(for: .think), .think)
        let wave = MascotMotionSample(action: .wave, progress: 0.5)
        XCTAssertLessThan(wave.armAngle, -25)
        XCTAssertEqual(wave.eyelid, 0)
        for pose in MascotPose.allCases {
            let right = MascotMotionSample(action: MascotAction(.correct), progress: 0.3)
            let wrong = MascotMotionSample(action: MascotAction(.wrong), progress: 0.3)
            XCTAssertEqual(right.pose(for: pose), .cheer)
            XCTAssertEqual(wrong.pose(for: pose), .oops)
            XCTAssertGreaterThan(right.lift, 0)
            XCTAssertLessThan(wrong.lift, 0)
        }
    }
}

final class LearningToolsTests: XCTestCase {
    func testCountPromptsKeepUnrelatedNotationIntact() {
        let count = CountingBoard.parse("数一数：△ ○ △，有几个三角形？")
        XCTAssertEqual(count?.symbols, Array("△○△"))
        XCTAssertEqual(count?.prompt, "有几个三角形？")
        XCTAssertNil(CountingBoard.parse("● + ● = 2"))
        XCTAssertNil(CountingBoard.parse("今天有几个小朋友？"))
    }

    func testNumberTrackDoesNotReplaceFractionOrTextEntry() {
        XCTAssertTrue(MathTool.usesTrack(q(type: .calculation, answer: "20")))
        for text in ["1/4", "12.1", "-8", "21", "02"] {
            XCTAssertFalse(MathTool.usesTrack(q(type: .calculation, answer: text)))
        }
        XCTAssertFalse(MathTool.usesTrack(q(type: .fillBlankText, answer: "8")))
        XCTAssertEqual(MathTool.mark(-4), 0)
        XCTAssertEqual(MathTool.mark(22), 20)
        XCTAssertEqual(MathTool.partition("1 和几组成 5？")?.first, 1)
        XCTAssertEqual(MathTool.partition("10可以分成6和□")?.total, 10)
        XCTAssertNil(MathTool.partition("1和几组成1？"))
    }

    func testOnlyUnambiguousVisualOptionsAreReplaced() {
        let roof = q(type: .choice, answer: "黄色三角形纸片", options: ["两块圆柱积木", "黄色三角形纸片"])
        XCTAssertEqual(MathTool.pieces(roof)?.map(\.kind), [.cylinder, .triangle])
        XCTAssertNil(MathTool.pieces(q(type: .choice, answer: "球", options: ["皮球滚了几米", "球"])))
        let floor = q(type: .choice, answer: "第2层", options: ["第2层", "第4层", "第1层", "第3层"])
        XCTAssertTrue(SchoolFloors.matches(floor))
        XCTAssertTrue(Grade.gradeAnswer(question: floor, userAnswer: "A"))
        XCTAssertFalse(Grade.gradeAnswer(question: floor, userAnswer: "B"))
    }

    func testFocusIsBookScopedAndPicksOneFrequentWeakSkill() {
        func entry(_ book: String, _ id: Int, _ point: String, _ box: Int = 1) -> MistakeEntry {
            var question = q(type: .calculation, answer: "8")
            question.knowledgePoint = point
            question.id = id
            var entry = SRS.newEntry(lessonId: book, question: question)
            entry.box = box
            return entry
        }
        let due = [entry("other", 0, "加法"), entry("this", 1, "加法")]
            + (2...8).map { entry("this", $0, "减法") }
            + (9...18).map { entry("this", $0, "加法", 2) }
        XCTAssertEqual(SRS.focusRound(due, lessons: ["this"]).map(\.question.id), [2,3,4,5,6])
        XCTAssertTrue(SRS.focusRound(due, lessons: ["none"]).isEmpty)
        XCTAssertEqual(SRS.focusRound([entry("a", 1, ""), entry("b", 2, "")], lessons: ["a","b"]).count, 1)
    }

    func testSpeechAndGazeRangeAcrossEveryCostume() {
        XCTAssertEqual(Set(MouthAnchor.skins.keys), Set(MascotRig.outfits.keys))
        for anchors in [MouthAnchor.original] + Array(MouthAnchor.skins.values) {
            for pose in MascotPose.allCases {
                let mouth = anchors[pose]
                XCTAssertTrue((350...620).contains(mouth.x) && (300...650).contains(mouth.y))
                XCTAssertGreaterThan(mouth.width, 20)
            }
        }
        XCTAssertEqual(AudioPlayer.openness(decibels: -160), 0)
        XCTAssertEqual(AudioPlayer.openness(decibels: -29), 0.5)
        XCTAssertEqual(AudioPlayer.openness(decibels: 0), 1)
        XCTAssertEqual(MascotMotionSample(action: .glance, progress: 0.45).gaze, 1)
        XCTAssertEqual(MascotMotionSample(action: .wink, progress: 0.45).eyelid, 1)
    }

    @MainActor
    func testOfflineOpeningLessonDrivesSpeechAndStopsCleanly() async throws {
        let audio = AudioPlayer.shared
        let settings = SettingsStore.shared
        let muted = settings.isMuted
        defer { audio.stop(); settings.isMuted = muted }
        settings.isMuted = false
        let book = "g1up-2026"
        let lesson = try DataLoader.shared.loadLesson(bookId: book, lessonId: "\(book)-u101-kp1")
        let path = try XCTUnwrap(lesson.questions.first?.audio?.question)
        XCTAssertNotNil(audio.resolve(path))
        audio.play(path: path)
        var peak = 0.0
        for _ in 0..<50 {
            try await Task.sleep(for: .milliseconds(32))
            peak = max(peak, audio.speechLevel)
            if peak > 0.1 { break }
        }
        XCTAssertGreaterThan(peak, 0.1)
        settings.isMuted = true
        XCTAssertFalse(audio.isPlaying)
        XCTAssertEqual(audio.speechLevel, 0)
    }
}
