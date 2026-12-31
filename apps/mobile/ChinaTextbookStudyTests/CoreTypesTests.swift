import XCTest
@testable import ChinaTextbookStudy

final class CoreTypesTests: XCTestCase {
    func testReadingQuestionUsesSharedGraderAndEvidence() throws {
        let raw = #"{"id":1,"type":"matching","question":"配一配","options":["甲","乙","丙","丁","二","三","四","一"],"answer":"A-4,B-1,C-2,D-3","explanation":"按顺序配对","evidence_sentence_indices":[1,3]}"#
        var item = try JSONDecoder().decode(StoryQuestion.self, from: Data(raw.utf8))
        XCTAssertEqual(item.evidenceSentenceIndices, [1,3])
        XCTAssertEqual(item.practiceQuestion.type, .matching)
        XCTAssertTrue(Grade.gradeAnswer(question: item.practiceQuestion, userAnswer: "B-1,A-4,C-2,D-3"))
        XCTAssertFalse(Grade.gradeAnswer(question: item.practiceQuestion, userAnswer: "A-1,B-4,C-2,D-3"))
        item.type = "word_order"
        item.options = ["回家","出发","到校"]
        item.answer = "出发,到校,回家"
        XCTAssertEqual(item.practiceQuestion.type, .wordOrder)
        XCTAssertTrue(Grade.gradeAnswer(question: item.practiceQuestion, userAnswer: item.answer))
        XCTAssertFalse(Grade.gradeAnswer(question: item.practiceQuestion, userAnswer: "到校,出发,回家"))
        item.type = "fill_blank"
        item.options = []
        item.answer = "24"
        XCTAssertEqual(item.practiceQuestion.type, .fillBlank)
        XCTAssertTrue(Grade.gradeAnswer(question: item.practiceQuestion, userAnswer: "24.0"))
    }

    func testLegacyStoryWithoutSkillsStillDecodes() throws {
        let raw = #"{"id":3,"type":"fill_blank_text","question":"We wait at the ___.","options":[],"answer":"bus stop","explanation":"等车。"}"#
        let item = try JSONDecoder().decode(StoryQuestion.self, from: Data(raw.utf8))
        XCTAssertNil(item.evidenceSentenceIndices)
        XCTAssertEqual(item.practiceQuestion.type, .fillBlankText)
        XCTAssertTrue(Grade.gradeAnswer(question: item.practiceQuestion, userAnswer: "Bus stop"))
    }

    /// The bundled seed index must decode cleanly and contain at least one book.
    func testSeedIndexDecodes() throws {
        let index = try DataLoader.shared.loadSeedIndex()
        XCTAssertFalse(index.books.isEmpty, "seed-index.json should ship with at least one book")
        // Spot-check a known field to catch silent CodingKey regressions.
        let first = index.books[0]
        XCTAssertFalse(first.id.isEmpty)
        XCTAssertFalse(first.fullName.isEmpty)
        XCTAssertGreaterThan(first.unitsCount, 0)
        for legacyId in ["g3up", "chinese-g2up", "chinese-g3up", "english-g3up", "science-g3up", "chinese-g5up"] {
            let revised = try XCTUnwrap(index.books.first { $0.id == legacyId + "-2026" })
            let legacy = try XCTUnwrap(index.books.first { $0.id == legacyId })
            XCTAssertEqual(revised.supersedes, legacyId)
            XCTAssertEqual(revised.editionLabel, "2026秋版")
            XCTAssertEqual(legacy.supersededBy, revised.id)
            XCTAssertNil(revised.supersededBy)
        }
        for legacyId in ["g1up", "g1down", "g2down", "g3down", "g4up", "g5up", "g6up"] {
            let revised = try XCTUnwrap(index.books.first { $0.id == legacyId + "-2026" })
            let legacy = try XCTUnwrap(index.books.first { $0.id == legacyId })
            XCTAssertEqual(revised.supersedes, legacyId)
            XCTAssertEqual(revised.editionLabel, "2022课标修订版")
            XCTAssertEqual(legacy.supersededBy, revised.id)
            XCTAssertNil(revised.supersededBy)
            XCTAssertEqual(revised.semester, legacy.semester)
        }
        XCTAssertEqual(index.books.count, 97)
        let parallel = index.books.filter { $0.schoolSystem == "5-4" }
        XCTAssertEqual(parallel.count, 36)
        XCTAssertEqual(index.books.filter { ($0.schoolSystem ?? "6-3") == "6-3" }.count, 61)
        let ids = Set(index.books.map(\.id))
        XCTAssertEqual(ids.count, index.books.count)
        for id in ["g3up-beishida-2026", "english-g3up-hujiao-2026"] {
            let book = try XCTUnwrap(index.books.first { $0.id == id })
            XCTAssertEqual(book.grade, 3)
            XCTAssertEqual(book.semester, "up")
            XCTAssertNil(book.supersedes)
            XCTAssertEqual(book.unitsCount, 8)
            XCTAssertTrue(book.hasStories == true)
            XCTAssertEqual(book.hasPassages == true, id.hasPrefix("english-"))
        }
        let url = try XCTUnwrap(Bundle.main.url(forResource: "ondemand-manifest", withExtension: "json"))
        let manifest = try JSONDecoder().decode(IosManifest.self, from: Data(contentsOf: url))
        XCTAssertEqual(manifest.books.count, ids.count)
        XCTAssertEqual(Set(manifest.books.map(\.bookId)), ids)
        XCTAssertEqual(parallel.filter { $0.subject == .math }.count, 10)
        XCTAssertEqual(parallel.filter { $0.subject == .science }.count, 10)
        XCTAssertEqual(parallel.filter { $0.subject == .english }.count, 6)
        XCTAssertEqual(parallel.filter { $0.subject == .chinese }.count, 10)
        let hasFourSubjectReading = index.books.contains { $0.subject == .science && $0.hasStories == true }
        if hasFourSubjectReading {
            for book in index.books {
                XCTAssertTrue(book.hasStories == true, book.id)
                XCTAssertNil(book.storySourceId, book.id)
            }
        }
        for book in parallel {
            XCTAssertTrue((1...5).contains(book.grade))
            XCTAssertNil(book.supersedes)
            XCTAssertNil(book.supersededBy)
            XCTAssertFalse((book.publisherLabel ?? "").isEmpty)
            XCTAssertFalse((book.sourceEdition ?? "").isEmpty)
            if book.subject == .chinese {
                if !hasFourSubjectReading {
                    let source = try XCTUnwrap(book.storySourceId)
                    XCTAssertTrue(ids.contains(source))
                    XCTAssertEqual(book.id, source + "-54-practice")
                }
                XCTAssertEqual(book.textbookPdf, "/textbook-pages/\(book.id)/book.pdf")
                XCTAssertEqual(book.editionLabel, "五四制·专题练习")
            } else {
                XCTAssertFalse((book.sourcePrinting ?? "").isEmpty)
            }
        }
    }

    /// QuestionType.rawValue must stay aligned with packages/core/src/types.ts.
    func testQuestionTypeRawValuesMatchTSEnum() {
        XCTAssertEqual(QuestionType.trueFalse.rawValue, "true_false")
        XCTAssertEqual(QuestionType.choice.rawValue, "choice")
        XCTAssertEqual(QuestionType.fillBlank.rawValue, "fill_blank")
        XCTAssertEqual(QuestionType.calculation.rawValue, "calculation")
        XCTAssertEqual(QuestionType.fillBlankText.rawValue, "fill_blank_text")
        XCTAssertEqual(QuestionType.wordOrder.rawValue, "word_order")
        XCTAssertEqual(QuestionType.matching.rawValue, "matching")
        XCTAssertEqual(QuestionType.wordProblem.rawValue, "word_problem")
    }

    /// Decode one real lesson JSON from apps/web/public/data/ to verify CodingKeys.
    func testCanDecodeRealLessonJSON() throws {
        // Sample JSON pulled from apps/web/public/data/books/g1up/lessons/g1up-u1-kp1.json
        // (kept small + inline to avoid bundling all data into the test target).
        let json = """
        {
          "id": "test-lesson",
          "title": "测试小课",
          "bookId": "g1up",
          "unitNumber": 1,
          "unitTitle": "数一数",
          "kpIndex": 0,
          "kpTotal": 3,
          "questions": [
            {
              "id": 1,
              "type": "choice",
              "score": 10,
              "difficulty": 1,
              "knowledge_point": "数数",
              "question": "下面哪个是 3？",
              "options": ["1", "2", "3", "4"],
              "answer": "3",
              "explanation": "因为 3 就是 3"
            }
          ],
          "knowledge": null
        }
        """.data(using: .utf8)!

        let lesson = try JSONDecoder().decode(Lesson.self, from: json)
        XCTAssertEqual(lesson.id, "test-lesson")
        XCTAssertEqual(lesson.questions.count, 1)
        XCTAssertEqual(lesson.questions[0].type, .choice)
        XCTAssertEqual(lesson.questions[0].knowledgePoint, "数数")
    }
    func testRevisedEditionAndLegacyMetadataDecode() throws {
        let legacy = """
        {"id":"chinese-g2up","grade":2,"semester":"up","subject":"chinese","gradeName":"二年级","semesterName":"上册","textbookName":"二年级上册","fullName":"语文","unitsCount":8,"lessonsCount":27}
        """.data(using: .utf8)!
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: legacy) as? [String: Any])
        XCTAssertNil(try JSONDecoder().decode(Book.self, from: legacy).supersededBy)
        fields["id"] = "chinese-g2up-2026"
        fields["supersedes"] = "chinese-g2up"
        fields["editionLabel"] = "2026秋版"
        let revised = try JSONDecoder().decode(Book.self, from: JSONSerialization.data(withJSONObject: fields))
        XCTAssertEqual(revised.supersedes, "chinese-g2up")
        XCTAssertEqual(revised.editionLabel, "2026秋版")
    }

    func testParallelSchoolSystemMetadataRoundTripAndLegacyCompatibility() throws {
        let json = """
        {"id":"g1up","grade":1,"semester":"up","subject":"math","gradeName":"一年级","semesterName":"上册","textbookName":"一年级上册","fullName":"数学","unitsCount":8,"lessonsCount":30}
        """.data(using: .utf8)!
        let legacy = try JSONDecoder().decode(Book.self, from: json)
        XCTAssertNil(legacy.schoolSystem)
        XCTAssertNil(legacy.publisherLabel)
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
        fields["id"] = "g1up-54-qingdao"
        fields["schoolSystem"] = "5-4"
        fields["publisherLabel"] = "青岛版"
        fields["sourceEdition"] = "2017年6月第7版"
        fields["sourcePrinting"] = "2021年6月第68次印刷"
        let parallel = try JSONDecoder().decode(Book.self, from: JSONSerialization.data(withJSONObject: fields))
        XCTAssertEqual(parallel.schoolSystem, "5-4")
        XCTAssertEqual(parallel.publisherLabel, "青岛版")
        XCTAssertEqual(parallel.sourceEdition, "2017年6月第7版")
        XCTAssertEqual(parallel.sourcePrinting, "2021年6月第68次印刷")
        XCTAssertNil(parallel.supersedes)
        XCTAssertNil(parallel.supersededBy)
        XCTAssertNotEqual(parallel.id, legacy.id)
        let reloaded = try JSONDecoder().decode(Book.self, from: JSONEncoder().encode(parallel))
        XCTAssertEqual(reloaded, parallel)
    }

    func testActivityPrerequisitesFollowCatalogOrder() throws {
        let json = """
        {"textbook":"数学","units":[
          {"unit_number":1,"title":"第一课","knowledge_points":[{"name":"甲","description":"甲","difficulty":1,"question_types":[]}]},
          {"unit_number":101,"title":"曹冲称象的故事","label":"综合与实践","knowledge_points":[{"name":"称重","description":"称重","difficulty":1,"question_types":[]}]},
          {"unit_number":4,"title":"乘法","knowledge_points":[{"name":"乘法","description":"乘法","difficulty":1,"question_types":[]}]},
          {"unit_number":102,"title":"数字编码","label":"综合与实践","knowledge_points":[{"name":"编码","description":"编码","difficulty":1,"question_types":[]}]}
        ]}
        """.data(using: .utf8)!
        let outline = try JSONDecoder().decode(Outline.self, from: json)
        let rows = outline.priorLessonMetas(bookId: "g3up-2026", beforeUnit: 4)
        XCTAssertEqual(rows.map(\.unitNumber), [1, 101])
        XCTAssertEqual(rows.last?.unitLabel, "综合与实践")
        XCTAssertEqual(outline.units[1].displayLabel, "综合与实践")
        XCTAssertEqual(outline.units[2].displayLabel, "第 4 单元")
        XCTAssertTrue(outline.priorLessonMetas(bookId: "g3up-2026", beforeUnit: 999).isEmpty)
        XCTAssertFalse(rows.contains { $0.id == "g3up-u101-kp1" })
    }

    @MainActor
    func testVersionedWebAudioResolvesToInstalledIOSAudio() throws {
        let root = DataLoader.shared.sandboxAudioRoot.appendingPathComponent("ff", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("edition-audio-fixture.m4a")
        let versioned = root.appendingPathComponent("edition-audio-fixture.edge-abc.m4a")
        defer {
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: versioned)
        }
        try Data([0, 1, 2]).write(to: file)
        try Data([3, 4, 5]).write(to: versioned)
        XCTAssertEqual(AudioPlayer.shared.resolve("/audio/ff/edition-audio-fixture.mp3?v=abc"), file)
        XCTAssertEqual(AudioPlayer.shared.resolve("/audio/ff/edition-audio-fixture.opus?v=def"), file)
        XCTAssertEqual(AudioPlayer.shared.resolve("audio/ff/edition-audio-fixture.m4a"), file)
        XCTAssertEqual(AudioPlayer.shared.resolve("/audio/ff/edition-audio-fixture.edge-abc.mp3?v=123"), versioned)
        XCTAssertTrue(AudioPlayer.shared.hasAllResolvable(["/audio/ff/edition-audio-fixture.mp3", "/audio/ff/edition-audio-fixture.edge-abc.mp3"]))
        try Data().write(to: versioned, options: .atomic)
        XCTAssertNil(AudioPlayer.shared.resolve("/audio/ff/edition-audio-fixture.edge-abc.mp3"))
        XCTAssertFalse(AudioPlayer.shared.hasAllResolvable(["/audio/ff/edition-audio-fixture.mp3", nil]))
        XCTAssertFalse(AudioPlayer.shared.hasAllResolvable([]))
    }

}

final class AnswerMascotTests: XCTestCase {
    func testOnlyTheVisibleMascotRespondsToGrading() {
        for visible in [false, true] {
            let placement = AnswerMascot(turn: 3, promptVisible: visible)
            for inPrompt in [false, true] {
                XCTAssertNil(placement.reaction(correct: nil, inPrompt: inPrompt))
                XCTAssertEqual(placement.reaction(correct: true, inPrompt: inPrompt),
                               inPrompt == visible ? .correct : nil)
                XCTAssertEqual(placement.reaction(correct: false, inPrompt: inPrompt),
                               inPrompt == visible ? .wrong : nil)
            }
        }
    }

    func testConsecutiveAnswersHaveIndependentReactionKeys() {
        let first = AnswerMascot(turn: 0, promptVisible: true)
        let second = AnswerMascot(turn: 1, promptVisible: true)
        XCTAssertNotEqual(first.key(checked: false), first.key(checked: true))
        XCTAssertNotEqual(first.key(checked: true), second.key(checked: true))
    }
}

final class AnswerInteractionTests: XCTestCase {
    @MainActor
    func testMissingPromptNeverSpeaksAnswerOrSynthesizesSystemVoice() {
        let player = AudioPlayer.shared
        let prompt = "8-2=□ \(UUID().uuidString)"
        defer { player.stop() }
        player.narrate(text: prompt, path: nil, preview: true)
        XCTAssertEqual(player.failedPrompt, prompt)
        XCTAssertNil(player.spokenQuestion)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.failedSpeechRun, player.currentRunId)
    }

    func testUnnumberedReadingsAndChantsDecodeInTheSameBook() throws {
        let data = Data(#"{"bookId":"english-g3up","subject":"english","textbook":"英语","passages":[{"id":"p1","bookId":"english-g3up","lessonNumber":null,"title":"Sing","kind":"chant","language":"English","sentences":[{"text":"Sing."}]},{"id":"p2","bookId":"english-g3up","lessonNumber":4,"title":"Words","kind":"dialogue","language":"English","sentences":[]}]}"#.utf8)
        let entries = try JSONDecoder().decode(BookPassages.self, from: data).passages
        XCTAssertEqual(entries.count, 2)
        XCTAssertNil(entries[0].lessonNumber)
        XCTAssertEqual(entries[0].kind, .chant)
        XCTAssertEqual(entries[1].lessonNumber, 4)
    }

    func testMultiChoiceRequiresAnExactSetAndAllowsUndo() {
        let q = Question(id: 42, type: .choice, score: 1, difficulty: 1, knowledgePoint: "",
                         question: "哪些是导体？", options: ["铜丝", "铁钉", "塑料尺"],
                         answer: "A、B", explanation: "", audio: nil)
        XCTAssertNil(Grade.correctChoiceLetter(question: q))
        XCTAssertTrue(Grade.gradeAnswer(question: q, userAnswer: "B、A"))
        XCTAssertTrue(Grade.gradeAnswer(question: q, userAnswer: "a, b"))
        for value in ["A", "B", "A、B、C", "A、B、B", "A、B、Z", ""] {
            XCTAssertFalse(Grade.gradeAnswer(question: q, userAnswer: value))
        }
        XCTAssertEqual(Grade.toggling("A", in: "B"), "A、B")
        XCTAssertEqual(Grade.toggling("A", in: "A、B"), "B")
        XCTAssertEqual(Grade.toggling("B", in: "B"), "")
    }

    func testOrderRequiresAllTokensButAllowsMistakes() {
        let q = Question(id: 1, type: .wordOrder, score: 1, difficulty: 1,
                         knowledgePoint: "", question: "", options: ["我", "来", "了"],
                         answer: "我,来,了", explanation: "", audio: nil)
        XCTAssertFalse(q.canSubmit(" "))
        XCTAssertFalse(q.canSubmit("我,来"))
        XCTAssertTrue(q.canSubmit("我,来,了"))
        XCTAssertTrue(q.canSubmit("我,了,来"))
    }
}

final class PracticeModeTests: XCTestCase {
    private func item(_ type: QuestionType, _ prompt: String, _ answer: String, _ options: [String] = []) -> Question {
        Question(id: 2, type: type, score: 1, difficulty: 1, knowledgePoint: "", question: prompt,
                 options: options, answer: answer, explanation: "", audio: nil)
    }

    func testConservativeRouting() {
        var count = item(.choice, "一共有几个？", "3", ["1","3","4"])
        XCTAssertEqual(count.practiceMode, .original)
        count.id = 1
        XCTAssertEqual(count.practiceMode, .counters)
        XCTAssertEqual(item(.choice, "在3○4中填哪个符号？", "<", ["=", "<", ">", "+"]).comparisonSides, ["3","4"])
        XCTAssertEqual(item(.choice, "一共有几个？", "3", ["1个","3","4"]).practiceMode, .original)
        XCTAssertEqual(item(.choice, "I ___ tall.", "am", ["am","is"]).practiceMode, .cloze)
        XCTAssertEqual(item(.choice, "___ or ___", "is", ["am","is"]).practiceMode, .original)
        XCTAssertEqual(item(.matching, "配对", "A-2,B-1", ["blue","red","红","蓝"]).practiceMode, .listenPairs)
        XCTAssertEqual(item(.matching, "把韵母和带它的音节配对。", "A-1,B-2", ["an","ang","班","帮"]).practiceMode, .original)
        XCTAssertEqual(item(.matching, "把每个音节和合适的读法连起来。", "A-1,B-2", ["zhi","chi","整体读 zhi","整体读 chi"]).practiceMode, .original)
        XCTAssertEqual(item(.matching, "将每条边与方向词配对。", "A-1,B-2", ["AB","CD","向左","向右"]).practiceMode, .original)
        XCTAssertEqual(item(.matching, "把词语结构配对。", "A-1,B-2", ["AABB","ABAB","高高兴兴","讨论讨论"]).practiceMode, .original)
        XCTAssertEqual(item(.calculation, "9+3=", "12").practiceMode, .original)
        XCTAssertEqual(item(.calculation, "30+3=", "33").practiceMode, .placeValue)
        XCTAssertEqual(item(.fillBlank, "填写分数", "1/3").practiceMode, .original)
    }

    func testRepeatedLettersAndChineseTokens() {
        for word in ["apple", "香蕉", "高高兴兴"] {
            let q = item(.fillBlankText, "拼一拼", word)
            XCTAssertEqual(q.practiceMode, word == "apple" ? .spelling : .characters)
            var bank = q.spellingBank
            XCTAssertEqual(bank, q.spellingBank)
            for char in word {
                guard let i = bank.firstIndex(of: String(char)) else { return XCTFail("Missing token") }
                bank.remove(at: i)
            }
            XCTAssertEqual(bank.count, 2)
        }
    }

    func testExactlyTwoEquivalentExpressions() {
        for n in 3...18 {
            let q = item(.calculation, "计算：2+\(n - 2)", String(n))
            XCTAssertEqual(q.practiceMode, .equalSums)
            XCTAssertEqual(Set(q.sumChoices).count, 4)
            XCTAssertEqual(q.sumChoices.filter { $0.total == n }.count, 2)
            XCTAssertFalse(Grade.gradeAnswer(question: q, userAnswer: "1、2"))
        }
    }
}

extension PracticeModeTests {
    func testNumberRecallUsesCanonicalChoiceAndRejectsOtherFormats() {
        let q = item(.choice, "一共有多少本？", "C", ["16", "30", "32", "34"])
        XCTAssertEqual(q.practiceMode, .numberRecall)
        for value in ["32", "０３２", "C"] {
            XCTAssertTrue(Grade.gradeAnswer(question: q, userAnswer: value))
        }
        for value in ["3", "-32", "32.1", "3/2", "٣٢", "32本", "1e2", ""] {
            XCTAssertFalse(Grade.gradeAnswer(question: q, userAnswer: value))
        }
        XCTAssertFalse(q.canSubmit("C"))
        XCTAssertEqual(q.feedbackAnswer, "32")
        XCTAssertEqual(item(.choice, "哪一项可能是得数？", "C", q.options).practiceMode, .original)
        XCTAssertEqual(item(.choice, "一共有多少本？", "C", ["1","2","03","4"]).practiceMode, .original)
    }
}

extension PracticeModeTests {
    @MainActor
    func testNumberWorkshopResources() throws {
        let questions = NumberWorkshop.library
        XCTAssertEqual(questions.count, 18)
        XCTAssertEqual(Set(questions.map(\.id)).count, 18)
        let groups = Dictionary(grouping: questions) { $0.numberTask?.visual.kind ?? "" }
        XCTAssertEqual(groups.mapValues(\.count), ["count": 6, "compare": 6, "share": 6])
        for q in questions {
            let task = try XCTUnwrap(q.numberTask)
            XCTAssertFalse(task.hints.isEmpty)
            let v = task.visual
            XCTAssertTrue(v.usable)
            let answer: String
            switch v.kind {
            case "count": answer = String(v.firstCount)
            case "share": answer = v.secondCount == v.firstCount ? "刚好够" : v.secondCount < v.firstCount ? "不够" : "够，还有剩下"
            default: answer = v.firstCount == v.secondCount ? "同样多" : (v.firstCount > v.secondCount ? v.firstName : v.secondName) + "多"
            }
            XCTAssertEqual(q.answer, answer)
            XCTAssertEqual(q.options.filter { $0 == answer }.count, 1)
            XCTAssertEqual(q.practiceMode, .numberPicture)
        }
    }

    func testRhythmDoesNotReplaceSpecializedOrAmbiguousItems() {
        var qs = (1...8).map { i in
            var q = item(.choice, "哪一种会飞？", "A", ["小燕子", "小鱼", "小猫"])
            q.id = i
            return q
        }
        XCTAssertEqual(LessonRhythm.eliminationIDs(qs), [4, 8])
        qs[3].options = ["小燕子", "小鱼", "小鱼 "]
        XCTAssertEqual(LessonRhythm.eliminationIDs(qs), [5])
        qs[3] = item(.choice, "I ___ tall.", "am", ["am","is"])
        XCTAssertEqual(LessonRhythm.eliminationIDs(qs), [8])
        XCTAssertEqual(LessonRhythm.retryPosition(after: 1, count: 9, exam: false), 4)
        XCTAssertEqual(LessonRhythm.retryPosition(after: 8, count: 9, exam: false), 9)
        XCTAssertEqual(LessonRhythm.retryPosition(after: 1, count: 9, exam: true), 9)
    }

    func testTwoCharacterWordsAndSingleDigitChoices() {
        func choices(_ options: [String]) -> [Question] {
            (1...5).map { n in
                var q = item(.choice, "选出最合适的词。", "B", options)
                q.id = n
                return q
            }
        }
        XCTAssertEqual(LessonRhythm.eliminationIDs(choices(["寒冷", "快乐", "悲伤", "虚弱"])), [4])
        XCTAssertTrue(LessonRhythm.eliminationIDs(choices(["3", "4", "5", "6"])).isEmpty)
        XCTAssertEqual(LessonRhythm.eliminationIDs(choices(["3", "4", "5", "6"]), exam: true), [4])
        XCTAssertEqual(LessonRhythm.eliminationIDs(choices(["米", "厘米", "小时"]), exam: true), [4])
        XCTAssertTrue(LessonRhythm.eliminationIDs(choices(["3", "4", "4"]), exam: true).isEmpty)
    }

    func testUndoEliminationClearsAnswer() {
        var state = EliminationState(count: 4)
        for i in [1, 2, 9, -1] { state.toggle(i) }
        XCTAssertEqual(state.answer, "")
        state.toggle(0)
        XCTAssertEqual(state.answer, "D")
        state.toggle(3)
        XCTAssertEqual(state.answer, "D")
        state.toggle(1)
        XCTAssertEqual(state.answer, "")
        state.toggle(3)
        XCTAssertEqual(state.answer, "B")
    }
}

extension PracticeModeTests {
    @MainActor
    func testUnavailableExplanationReportsFailureAndRespectsMute() {
        let player = AudioPlayer.shared
        let settings = SettingsStore.shared
        let wasMuted = settings.isMuted
        defer { player.stop(); settings.isMuted = wasMuted }
        player.stop()
        let run = player.currentRunId
        settings.isMuted = true
        player.narrate(text: "这是一个正方体。", path: nil)
        XCTAssertEqual(player.currentRunId, run)
        settings.isMuted = false
        let text = "缺失的解析 \(UUID().uuidString)"
        player.narrate(text: text, path: "/audio/ff/nonexistent-explanation.mp3")
        XCTAssertFalse(player.isPlaying)
        XCTAssertNil(player.spokenQuestion)
        XCTAssertEqual(player.failedPrompt, text)
        XCTAssertEqual(player.failedSpeechRun, player.currentRunId)
        XCTAssertGreaterThan(player.currentRunId, run)
        player.stop()
        XCTAssertFalse(player.isPlaying)
        XCTAssertNil(player.spokenQuestion)
    }
}

extension PracticeModeTests {
    func testCompassTilesAndPunctuation() {
        let q = item(.choice, "面向东，右手指向哪边？", "南", ["西","北","南","东"])
        XCTAssertEqual(q.practiceMode, .compass)
        XCTAssertTrue(Grade.gradeAnswer(question: q, userAnswer: "C"))
        XCTAssertFalse(Grade.gradeAnswer(question: q, userAnswer: "A"))
        XCTAssertEqual(item(.choice, "字谜", "朋", ["朋","木","林","明"]).practiceMode, .singleTile)
        let marks = ["。", "？", "！", "，"]
        XCTAssertEqual(item(.choice, "选择标点：你好吗（）", "？", marks).practiceMode, .punctuation)
        XCTAssertEqual(item(.choice, "两处标点（）和（）", "？", marks).practiceMode, .original)
        XCTAssertEqual(item(.choice, "$7 ___ 10$", "<", [">","<"," =","+"]).practiceMode, .comparison)
        XCTAssertEqual(item(.choice, "一共有几支铅笔？", "5支", ["3支","5支","6支"]).counterValues, [3,5,6])
    }

    func testLeagueGoalsRespectTieBreaksAndTier() {
        let scores = [110,98,70,60,50,40,32]
        let base = League.standings(userXp: 30, botXps: scores)
        XCTAssertEqual(League.WeeklyTarget.make(base, tier: .gold), .catchRank(rank: 5, xp: 20))
        XCTAssertEqual(League.WeeklyTarget.make(base, tier: .diamond), .catchRank(rank: 7, xp: 2))
        XCTAssertEqual(League.WeeklyTarget.make(League.standings(userXp: 50, botXps: scores), tier: .gold), .movingUp)
        XCTAssertEqual(League.WeeklyTarget.make(League.standings(userXp: 110, botXps: scores), tier: .gold), .leading)
        XCTAssertNil(League.WeeklyTarget.make([], tier: .gold))
    }

    @MainActor
    func testAchievementShareCardRendersAtExportResolution() throws {
        let badge = ShareCard.BadgeData(icon: .star, tint: .orange, headline: "成就解锁！",
                                        title: "第一次完成一节课", subtitle: "今天也学会了新知识")
        let output = try XCTUnwrap(ShareCard.renderBadge(badge)?.cgImage)
        XCTAssertEqual(output.width, 1080)
        XCTAssertEqual(output.height, 1440)
    }

    @MainActor
    func testComboMilestones() {
        XCTAssertEqual((1...21).filter { ComboOverlayView.isMilestone($0) }, [3,5,10,15,20])
    }
}

final class AnswerBeatTests: XCTestCase {
    func testMarkAndHighlightMeetOnTheSoundAccent() {
        let secondAttack = TimeInterval(SFXEngine.rewardAccentMilliseconds) / 1_000
        let peak = AnswerBeat(at: secondAttack)
        XCTAssertEqual(peak.drawn, 1)
        XCTAssertEqual(peak.travel, 0.5)
        XCTAssertEqual(peak.strength, 1)
        XCTAssertLessThan(AnswerBeat(at: secondAttack - 0.016).strength, peak.strength)
        XCTAssertLessThan(AnswerBeat(at: secondAttack + 0.016).strength, peak.strength)
        XCTAssertEqual(AnswerBeat(at: 0).drawn, 0)
        XCTAssertEqual(AnswerBeat(at: 1), .settled)
        XCTAssertEqual(AnswerBeat.settled.drawn, 1)
        XCTAssertEqual(AnswerBeat.settled.strength, 0)
    }

    func testStreakEmphasisIsReservedForMilestonesAndFitsHeader() {
        let peak = AnswerBeat(at: AnswerBeat.peak)
        let normal = peak.emphasis(combo: 1)
        XCTAssertGreaterThan(peak.emphasis(combo: 3), normal)
        XCTAssertGreaterThan(peak.emphasis(combo: 5), peak.emphasis(combo: 3))
        XCTAssertGreaterThan(peak.emphasis(combo: 10), peak.emphasis(combo: 5))
        for count in 1...40 {
            if AnswerMilestone.at(count) == nil { XCTAssertEqual(peak.emphasis(combo: count), normal) }
            if count >= 10 && count.isMultiple(of: 5) {
                XCTAssertEqual(peak.emphasis(combo: count), peak.emphasis(combo: 10))
            }
            XCTAssertLessThanOrEqual(16 * (1 + peak.emphasis(combo: count)), 18.5)
            XCTAssertEqual(AnswerBeat.settled.emphasis(combo: count), 0)
        }
    }
}
