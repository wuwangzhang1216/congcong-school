import Foundation

/// Child-facing names only. The original titles and identifiers remain intact
/// for content matching, saved progress, downloads and textbook narration.
enum LessonPreview {
    struct Hint: Equatable {
        let text: String
        let audio: String?

        init(_ text: String, audio: String? = nil) {
            self.text = text
            self.audio = audio
        }
    }

    private struct Opening {
        let title: String
        let cue: String
        let instruction: String

        init(_ title: String, when cue: String, _ instruction: String) {
            self.title = title
            self.cue = cue
            self.instruction = instruction
        }
    }

    // Downloaded editions can change the order of their exercises. Only give
    // a concrete example when it still describes the actual first question.
    private static let openings: [String: Opening] = [
        "g1up-2026-u101-kp1": Opening("在校园里找数学", when: "教室在哪一层",
                                     "从下往上数，教室在第几层，就点亮第几层。"),
        "g1up-2026-u101-kp2": Opening("找找身边的形状", when: "展示板",
                                     "看看展示板的正面。想一想，它是什么形状？"),
        "g1up-2026-u101-kp3": Opening("数一数有几个", when: "圆",
                                     "从左往右，一个圆数一次。最后数到几，就有几个圆。"),
        "g1up-2026-u101-kp4": Opening("准备好上课啦", when: "上课",
                                     "上课铃响了，你在做什么？选出按时上课的做法。"),
        "g1up-2026-u1-kp1": Opening("认识 1 到 5", when: "圆点",
                                   "用手指着圆点，一个一个数。选出你数到的最后一个数。"),
        "g1up-54-qingdao-u101-kp1": Opening("数一数小海星", when: "海星",
                                            "从左往右数，每张卡片只数一次。你找到了几只海星？"),
        "g1up-54-qingdao-u1-kp1": Opening("认识 1 到 5", when: "圆点",
                                         "从左往右数一数，卡片上一共有几个圆点？"),
        "g1up-u1-kp1": Opening("数一数，认一认", when: "数数",
                              "指着物品一个一个数。想一想，怎么数才不会漏掉？"),
        "g1down-u1-kp1": Opening("认一认平面图形", when: "正方形",
                                "想象一个正方形。用手指画一画，比一比它的四条边。"),
        "g1down-2026-u1-kp1": Opening("认一认平面图形", when: "角",
                                     "顺着图形的边走一圈。哪些地方是弯的？哪里有角？"),
        "g1down-54-qingdao-u1-kp1": Opening("现在是几时", when: "钟面",
                                           "钟面上，短针是时针，长针是分针。看看它们指着几。"),
        "chinese-g1up-u1-kp1": Opening("我是小学生", when: "升国旗",
                                      "升国旗啦！我们该怎么站？听一听，选“对”或“错”。"),
        "chinese-g1up-u1-kp2": Opening("养成读书好习惯", when: "读书",
                                      "拿起书，试着读一读。眼睛离书多远才舒服呢？"),
        "chinese-g1up-u1-kp3": Opening("在学校有礼貌", when: "老师",
                                      "在学校遇到老师，你会怎么打招呼？"),
        "chinese-g1up-54-practice-u1-kp1": Opening("看图认汉字", when: "日",
                                                  "古人怎么写“日”呢？听一听，想想它像什么。"),
        "chinese-g1down-u1-kp1": Opening("读一读四季的词", when: "夏雨",
                                        "读一读“夏雨落”。哪个字说的是雨的动作？"),
        "chinese-g1down-54-practice-u1-kp1": Opening("读一读四季的词", when: "夏雨",
                                                    "读一读“夏雨落”。哪个字说的是雨的动作？"),
        "science-g1up-u1-kp1": Opening("找一找，谁是植物", when: "塑料花",
                                      "有的花会长大，有的花是人做的。想想它们有什么不同。"),
        "science-g1up-54-qingdao-u1-kp1": Opening("像科学家一样观察", when: "叶",
                                                 "看看叶子的颜色和形状。哪句话说的是眼睛能看到的？"),
        "science-g1down-u1-kp1": Opening("说说物品的样子", when: "苹果",
                                        "想象你手里有一个苹果。哪个词说的是它的颜色？"),
        "science-g1down-54-qingdao-u1-kp1": Opening("找空气", when: "塑料袋",
                                                   "袋子里没装水，也没装沙子。猜猜是什么让它鼓了起来？")
    ]

    static func title(lessonId: String, fallback: String) -> String {
        openings[lessonId]?.title ?? fallback
    }

    static func unitName(number: Int, label: String?, title: String) -> String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let custom = label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // 101 etc. are synthetic keys for inserts like 起始活动 in older packs.
        let prefix = custom.isEmpty ? ((1...99).contains(number) ? "第 \(number) 单元" : "") : custom
        if prefix.isEmpty || name.hasPrefix(prefix) { return name }
        if custom.isEmpty, name.hasPrefix("第"), name.prefix(8).contains("单元") { return name }
        return name.isEmpty ? prefix : "\(prefix) · \(name)"
    }

    static func isLearnerFacing(_ text: String) -> Bool {
        !["学生通过", "学生应", "学生能", "教学目标", "教学内容", "教师", "培养", "掌握", "素养", "引导",
          "内化", "给我一点提示"].contains(where: text.contains)
    }

    static func hint(for lesson: Lesson, knowledge: KnowledgeSummary) -> Hint {
        if let first = lesson.questions.first, CampusScene(question: first) == .desks {
            return Hint("点一张，数一张。\n数完选出课桌的总数。")
        }
        if let opening = openings[lesson.id], lesson.questions.first?.question.contains(opening.cue) == true {
            return Hint(opening.instruction)
        }
        // The older bundled book and its downloadable revision use the same
        // lesson ID. Only the latter opens with an illustrated apple count.
        if lesson.id == "g1up-u1-kp1", lesson.questions.first?.question.contains("苹果") == true {
            return Hint("一个一个数苹果。最后数到几，就有几个苹果。")
        }
        // Keep an existing short, learner-facing explanation and its matching
        // recording together. Never play the old script under new wording.
        for (text, audio) in [(knowledge.tips, knowledge.audio?.tips),
                              (knowledge.coreConcept, knowledge.audio?.coreConcept)] {
            let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !line.isEmpty, line.count <= 48, isLearnerFacing(line) {
                return Hint(line, audio: audio)
            }
        }
        switch lesson.questions.first?.type {
        case .trueFalse: return Hint("想一想，这句话说得对吗？选“对”或“错”。")
        case .choice: return Hint("先看题目问什么，再从下面选出答案。")
        case .fillBlank, .fillBlankText: return Hint("读一读，想想空着的地方少了什么，把它补上。")
        case .calculation: return Hint("看清数字和符号，算一算，再填上答案。")
        case .wordOrder: return Hint("读一读这些词，按顺序点一点，把它们连成一句话。")
        case .matching: return Hint("找一找，哪些能配成一对？点一点，把它们连起来。")
        case .wordProblem: return Hint("先看看题目告诉了你什么，再想一想要算什么。")
        case nil: return Hint("准备好了吗？我们一起试一试。")
        }
    }
}

extension Book {
    var pathStageLabel: String { gradeName + semesterName }
}

extension PathMapNode {
    /// The map expresses the skill to practise. Keep the official textbook
    /// title in the guide, in search results and in downloaded content.
    var learningGoal: String {
        switch unitTitle {
        case "准备课" where id.hasPrefix("g1up-u1-"): return "数一数，比多少"
        case "数学游戏" where id.hasPrefix("g1up-2026-u101-"): return "在校园里发现数学"
        case "位置" where id.hasPrefix("g1up-u2-"): return "分清上下、前后和左右"
        case "1~5的认识和加减法", "5以内数的认识和加、减法": return "认识 1 到 5，练习加减法"
        case "6~10的认识和加减法", "6～10的认识和加、减法": return "认识 6 到 10，练习加减法"
        case "11~20各数的认识", "11～20的认识": return "认识 11 到 20"
        case "20以内的进位加法": return "练习 20 以内的进位加法"
        case "总复习", "复习与关联": return "复习这学期学过的内容"
        default: return unitTitle
        }
    }
}
