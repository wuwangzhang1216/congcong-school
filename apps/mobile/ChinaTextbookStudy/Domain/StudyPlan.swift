import Foundation

enum StudyPlan {
    typealias History = [String: [String: SkillSample]]
    static func skill(_ question: Question) -> String {
        let name = question.knowledgePoint.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "综合练习" : name
    }

    static func record(_ questions: [Question], missed: Set<Int>, in progress: inout UserProgress, now: Date) {
        let date = SRS.todayString(now: now)
        let start = SRS.dateString(daysFromNow: -27, now: now)
        var history = (progress.skillHistory ?? [:]).filter { $0.key >= start && $0.key <= date }
        var today = history[date] ?? [:]
        for q in questions {
            let key = skill(q)
            today[key, default: .init()].seen += 1
            if !missed.contains(q.id) { today[key, default: .init()].right += 1 }
        }
        history[date] = today
        progress.skillHistory = history
    }

    static func totals(_ history: History, from start: String, to end: String) -> [String: SkillSample] {
        var scores: [String: SkillSample] = [:]
        for (day, items) in history where day >= start && day <= end {
            for (skill, row) in items {
                scores[skill, default: .init()].seen += row.seen
                scores[skill, default: .init()].right += row.right
            }
        }
        return scores
    }

    static func rate(_ sample: SkillSample) -> Double {
        Double(sample.right) / Double(max(1, sample.seen))
    }

    /// Offer number options earlier on skills the child has struggled with.
    /// A first visit still starts with independent recall.
    static func needsSupport(_ q: Question, history: History, now: Date = Date()) -> Bool {
        guard !q.knowledgePoint.isEmpty else { return false }
        let key = skill(q)
        let start = SRS.dateString(daysFromNow: -13, now: now)
        let end = SRS.todayString(now: now)
        var total = SkillSample()
        for (day, records) in history where day >= start && day <= end {
            guard let row = records[key] else { continue }
            total.seen += row.seen
            total.right += row.right
        }
        return total.seen >= 3 && rate(total) < 0.6
    }

    /// Never advance a future SRS date. Break ties using the existing order.
    static func priority(_ due: [MistakeEntry], history: History, now: Date = Date()) -> [MistakeEntry] {
        let scores = totals(history, from: SRS.dateString(daysFromNow: -13, now: now), to: SRS.todayString(now: now))
        func rank(_ entry: MistakeEntry) -> Double {
            let stat = scores[skill(entry.question)]
            let success = stat.map(rate) ?? 0.5
            return Double(entry.box ?? 1) + success * 0.9
        }
        return due.enumerated().sorted {
            let a = rank($0.element)
            let b = rank($1.element)
            return a == b ? $0.offset < $1.offset : a < b
        }.map(\.element)
    }

    /// Generate only unambiguous integer expressions with exact answers.
    static func arithmetic(_ q: Question, harder: Bool) -> Question? {
        guard q.type == .calculation, q.numberTask == nil,
            let expr = q.question.wholeMatch(
                of: #/^\s*([0-9]{1,3})\s*([+＋－\-−×÷])\s*([0-9]{1,3})\s*(?:[=＝]\s*[□＿_]*)?\s*$/#),
            let a = Int(expr.1), let b = Int(expr.3), a > 0, b > 0
        else { return nil }
        let x: Int
        let y: Int
        let n: Int
        let op: String
        switch String(expr.2) {
        case "+", "＋":
            guard Int(q.answer) == a + b else { return nil }
            op = "+"
            x = harder ? a + 1 : max(1, a - 1)
            y = x == a ? b + 1 : b
            n = x + y
        case "-", "−", "－":
            guard a > b, Int(q.answer) == a - b else { return nil }
            op = "−"
            x = harder ? a + 2 : a + 1
            y = b
            n = x - y
        case "×":
            guard a <= 10, b <= 10, Int(q.answer) == a * b else { return nil }
            op = "×"
            x = harder && a < 10 ? a + 1 : (a > 1 ? a - 1 : 2)
            y = b
            n = x * y
        default:
            guard a % b == 0, Int(q.answer) == a / b else { return nil }
            op = "÷"
            n = harder || a / b == 1 ? a / b + 1 : a / b - 1
            y = b
            x = n * y
        }
        guard x <= 999, n <= 999 else { return nil }
        var copy = q
        copy.question = "\(x) \(op) \(y) = □"
        copy.answer = String(n)
        copy.explanation = "\(x) \(op) \(y) = \(n) 。"
        copy.audio = nil
        copy.hint = nil
        return copy
    }

    /// Never fabricate a factual answer or promote the original SRS card on a variant.
    static func alternate(_ entry: MistakeEntry, pool: [Question], scores: [String: SkillSample]) -> Question? {
        let q = entry.question
        let score = scores[skill(q)]
        let harder = score.map { $0.seen >= 3 && rate($0) >= 0.8 } ?? false
        let target = max(1, q.difficulty + (harder ? 1 : -1))
        if let generated = arithmetic(q, harder: harder) { return generated }
        guard !q.knowledgePoint.isEmpty else { return nil }
        return pool.filter {
            $0.id != q.id && $0.question != q.question && $0.knowledgePoint == q.knowledgePoint
                && $0.question.range(
                    of: "上题|上文|前文|上一题|上面的|短文|材料|这篇|文中|课文|下图|看图|插图|如图|图中|听录音|听一听", options: .regularExpression) == nil
        }.min { abs($0.difficulty - target) < abs($1.difficulty - target) }
    }
}
