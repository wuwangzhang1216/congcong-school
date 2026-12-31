import Foundation

/// A first encounter with cardinal and ordinal numbers. Illustrations are
/// identified by the authored prompt, never inferred from a correct answer.
enum CampusScene: String {
    case desks = "教室里有几张课桌？"
    case flags = "从左往右数，星星旗排第几？"

    var instruction: String { self == .desks ? "点一点，数一数" : "找一找，排第几" }
    var options: [String] { self == .desks ? ["2","3","4"] : ["1","2","3"] }
    var answer: String { self == .desks ? "B" : "C" }
    var hint: String {
        self == .desks ? "先数靠黑板的课桌，再数靠近你的课桌。" : "从最左边开始数，数到星星就停。"
    }
    var explanation: String {
        self == .desks ? "前排 2 张，后排 1 张，合起来是 3 张课桌。" : "星星前面有 2 面旗，再数上星星旗，它排第 3。"
    }

    init?(question: Question) {
        guard question.type == .choice, let scene = Self(rawValue: question.question),
              question.options == scene.options else { return nil }
        self = scene
    }

    /// Preserve the original downloaded file and the content key of existing
    /// unfinished sessions. Only adapt known tasks in this specific revision.
    static func lesson(_ source: Lesson, resuming session: ActiveLessonSession?) -> Lesson {
        guard source.id == "g1up-2026-u101-kp1", source.bookId == "g1up-2026",
              source.questions.count == 6 else { return source }
        let questions = source.questions
        guard questions[0].question == "把每处物品情况和对应的总数连起来。",
              questions[0].options.first == "教室前面有2张课桌，后面有1张课桌",
              questions[1].question == "按从前到后数，把前面有几个班和所在班的顺序连起来。",
              questions.prefix(2).allSatisfy({ $0.type == .matching && $0.answer == "A-2,B-4,C-1,D-3" })
        else { return source }
        if let session, (!session.solvedIds.isEmpty || !session.missedIds.isEmpty),
           LessonSessionCompatibility.canResume(session, lesson: source),
           LessonSessionCompatibility.hasValidQueue(session, lesson: source) { return source }

        var lesson = source
        for (i, scene) in [Self.desks, .flags].enumerated() {
            let original = questions[i]
            // The local narration index looks up the new wording. Do not
            // carry the original matching exercise's recordings into it.
            lesson.questions[i] = Question(id: original.id, type: .choice, score: original.score,
                difficulty: original.difficulty, knowledgePoint: original.knowledgePoint,
                question: scene.rawValue, options: scene.options, answer: scene.answer,
                explanation: scene.explanation, audio: nil, hint: scene.hint)
        }
        let line = questions[4]
        if line.type == .matching,
           line.options == ["小青左边第1个人","小青左边第2个人","小青左边第3个人","开始数的人","小兰","小青","小月","小林"],
           line.answer == "A-3,B-4,C-1,D-2" {
            lesson.questions[4].question = "从左到右：小兰、小林、小月、小青。\n从小青开始，向左数。"
            lesson.questions[4].options = ["左边第1人","左边第2人","左边第3人","开始数的人"] + Array(line.options.suffix(4))
            lesson.questions[4].audio = nil
        }
        return lesson
    }
}
