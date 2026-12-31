import Foundation

/// Keep guidance independent from the solution and from choice order.
enum StudyCoach {
    static func authored(_ q: Question) -> String? {
        guard let text = q.hint?.trimmingCharacters(in: .whitespacesAndNewlines),
            !text.isEmpty, text != q.explanation, text != q.answer, text.count <= 220,
            !text.contains("正确答案")
        else { return nil }
        // “检查答案是否符合…” and word-count constraints do not reveal a solution.
        if text.contains("答案是") {
            let constraint = #"答案是(?:否(?=[\p{Han}])|[一二三四五六七八九十两]+个字(?=[。，；！]|$))"#
            let rest = text.replacingOccurrences(of: constraint, with: "", options: .regularExpression)
            if rest.contains("答案是") || text.contains("答案是" + q.answer) { return nil }
        }
        return text
    }

    static func cue(_ q: Question) -> String {
        if let scene = CampusScene(question: q) {
            return scene == .desks ? "每张课桌只点一次。点过的桌子会出现数字。" : "找出有星星的旗子。题目问它排第几。"
        }
        switch q.type {
        case .calculation, .wordProblem:
            if q.question.contains("÷") { return "想想要平均分成几份，可以用乘法检查结果。" }
            if q.question.contains("×") { return "先看有几组，每组有多少。可以画小圈帮忙。" }
            return "先找出已知的数，再想想要求的是总数、相差的数，还是每份的数。"
        case .matching: return "先连最确定的一对，再看剩下的词。"
        case .trueFalse: return "找出这句话最关键的词。能举个例子试一试吗？"
        case .wordOrder: return "先找开头和结尾，再把中间的词读顺。"
        case .fillBlankText, .fillBlank: return "把空格前后连起来读，想想这里少了什么。"
        case .choice:
            if q.question.contains("不正确") || q.question.contains("错误") { return "注意题目要找的是说错的那一项。逐项对照题干。" }
            if q.question.contains("楼") && q.question.contains("层") { return "从最下面一层往上数，留意题目问的是哪一层。" }
            if q.question.contains("平面图形") { return "沿着图形的边走一圈，数一数边和角。" }
            if q.question.contains("立体图形") || q.question.contains("方体") { return "数一数有几个面，看看每个面的形状。" }
            return "先找出题目问的是什么，再逐个对照选项。"
        }
    }

    static func steps(_ q: Question) -> [String] {
        let first = cue(q)
        if let hint = authored(q), hint != first { return [first, hint] }
        return [first]
    }

    static func losesHeart(wrong: Bool, repeated: Bool) -> Bool { wrong && !repeated }

    static func guide(_ q: Question, repeated: Bool, exam: Bool, hearts: Int) -> Bool {
        !exam && !repeated && hearts > 0 && authored(q) != nil
    }

    static func numericChoices(_ q: Question) -> Bool {
        !q.options.isEmpty
            && q.options.allSatisfy {
                $0.range(of: #"^\s*[0-9]{1,4}\s*(?:个|朵|颗|只|层|块|厘米|米)?\s*$"#, options: .regularExpression) != nil
            }
    }
}
