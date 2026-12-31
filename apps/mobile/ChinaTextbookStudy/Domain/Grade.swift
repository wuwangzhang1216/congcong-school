import Foundation

/// Shared grader for iOS classroom, review and reading questions.
///
/// Tolerances:
///   - whitespace, full-width vs half-width punctuation
///   - case-insensitive
///   - decimal formatting, preserving units, signs and grouping
///   - matching pairs are order-independent set equality
enum Grade {
    private static let trueValues: Set<String> = ["对", "正确", "true", "t", "✓", "√", "y", "yes"]
    private static let falseValues: Set<String> = ["错", "错误", "false", "f", "✗", "×", "n", "no"]

    static func gradeAnswer(question: Question, userAnswer: String) -> Bool {
        let trimmed = userAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return false }
        let correct = question.answer

        switch question.type {
        case .trueFalse:
            let u = normalize(userAnswer)
            let c = normalize(correct)
            let userIsTrue = trueValues.contains(trimmed) || trueValues.contains(u)
            let userIsFalse = falseValues.contains(trimmed) || falseValues.contains(u)
            let correctIsTrue = trueValues.contains(correct.trimmingCharacters(in: .whitespacesAndNewlines))
                || trueValues.contains(c)
            if userIsTrue || userIsFalse {
                return userIsTrue == correctIsTrue
            }
            return u == c

        case .choice:
            if let required = multiChoice(question) {
                return labels(trimmed, count: question.options.count) == required
            }
            guard let c = correctChoiceLetter(question: question) else { return false }
            if folded(trimmed).uppercased() == c { return true }
            guard let supplied = Question.wholeNumber(trimmed), question.practiceMode == .numberRecall,
                  let first = c.utf8.first,
                  let expected = Question.wholeNumber(question.options[Int(first) - 65]) else { return false }
            return supplied == expected

        case .fillBlank, .calculation, .wordProblem:
            if let number = decimal(correct) {
                return decimal(trimmed) == number
            }
            // Older lessons may ask for fractions or a value with its unit.
            return normalizeText(trimmed) == normalizeText(correct)

        case .fillBlankText:
            return normalizeText(userAnswer) == normalizeText(correct)

        case .wordOrder:
            return normalizeWordOrder(userAnswer) == normalizeWordOrder(correct)

        case .matching:
            let userPairs = parseMatchingAnswer(userAnswer)
            let correctPairs = parseMatchingAnswer(correct)
            return !correctPairs.isEmpty && userPairs == correctPairs
        }
    }

    // MARK: - normalization helpers

    private static func labels(_ value: String, count: Int) -> Set<String>? {
        let tokens = folded(value).uppercased().components(separatedBy: CharacterSet(charactersIn: "、,"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard tokens.count >= 2, Set(tokens).count == tokens.count, tokens.allSatisfy({
            $0.utf8.count == 1 && (65..<(65 + count)).contains(Int($0.utf8.first!))
        }) else { return nil }
        return Set(tokens)
    }

    static func multiChoice(_ question: Question) -> Set<String>? {
        guard question.type == .choice, !question.options.contains(question.answer) else { return nil }
        return labels(question.answer, count: question.options.count)
    }

    static func toggling(_ letter: String, in answer: String) -> String {
        var selected = Set(answer.split(separator: "、").map(String.init))
        if !selected.insert(letter).inserted { selected.remove(letter) }
        return selected.sorted().joined(separator: "、")
    }

    static func correctChoiceLetter(question: Question) -> String? {
        if multiChoice(question) != nil { return nil }
        let answer = question.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        let exact = question.options.firstIndex { $0.trimmingCharacters(in: .whitespacesAndNewlines) == answer }
        let normalized = question.options.firstIndex { normalize($0) == normalize(answer) }
        let stripped = question.options.firstIndex { normalize(stripOptionPrefix($0)) == normalize(answer) }
        if let index = exact ?? normalized ?? stripped {
            return String(UnicodeScalar(65 + index)!)
        }
        let raw = answer.uppercased()
        guard let first = raw.first, ("A"..."D").contains(String(first)) else { return nil }
        let tail = raw.dropFirst()
        guard tail.isEmpty || tail.first == "." || tail.first == "、" else { return nil }
        let label = String(first)
        guard let scalar = label.unicodeScalars.first,
              Int(scalar.value) - 65 < question.options.count else { return nil }
        return label
    }

    static func normalize(_ s: String) -> String {
        var out = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        out = out.components(separatedBy: .whitespacesAndNewlines).joined()
        let pairs: [(String, String)] = [
            ("，", ","), ("。", "."), ("（", "("), ("）", ")"), ("：", ":"),
        ]
        for (k, v) in pairs { out = out.replacingOccurrences(of: k, with: v) }
        return out
    }

    /// Strip leading "A. " / "B、" prefixes from option text.
    private static func stripOptionPrefix(_ s: String) -> String {
        guard let first = s.first, ("A"..."D").contains(String(first).uppercased()) else { return s }
        var idx = s.index(after: s.startIndex)
        if idx < s.endIndex {
            let c = s[idx]
            guard c == "." || c == "、" else { return s }
            idx = s.index(after: idx)
            while idx < s.endIndex, s[idx].isWhitespace { idx = s.index(after: idx) }
            return String(s[idx...])
        }
        return s
    }

    private static func folded(_ s: String) -> String {
        s.folding(options: .widthInsensitive, locale: nil)
            .replacingOccurrences(of: "−", with: "-")
    }

    /// Compare complete decimal literals exactly. Stripping unknown characters
    /// would let "4×9" pass for "49", and a floating-point epsilon accepts
    /// nearby but distinct values. Allow a sign, leading zeros and trailing zeros.
    private static func decimal(_ s: String) -> String? {
        var digits = folded(s.trimmingCharacters(in: .whitespacesAndNewlines))[...]
        let negative = digits.first == "-"
        if negative || digits.first == "+" { digits = digits.dropFirst() }
        let parts = digits.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, parts.contains(where: { !$0.isEmpty }),
              parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
        let whole = parts[0].drop { $0 == "0" }
        var fraction = parts.count == 2 ? parts[1] : ""
        while fraction.last == "0" { fraction = fraction.dropLast() }
        if whole.isEmpty && fraction.isEmpty { return "0" }
        return (negative ? "-" : "") + whole + "." + fraction
    }

    private static func normalizeText(_ s: String) -> String {
        let text = folded(s).lowercased().replacingOccurrences(of: "’", with: "'")
        // isNumber alone also matches Han characters such as 一 and 拾.
        let mathOrNumber = text.contains { ($0.isASCII && $0.isNumber) || "+-×÷*/=<>".contains($0) }
        var out = ""
        var separated = false
        for character in text {
            // A period can be a decimal point (including a leading ".5").
            // Keep internal punctuation in dates, times and expressions.
            if !mathOrNumber && character == "." { continue } // e.g. U.S.A.
            if character.isWhitespace || (!mathOrNumber && "。,!?:;()\"".contains(character)) {
                separated = true
                continue
            }
            if separated, let last = out.last, last.isASCII && character.isASCII,
               (last.isNumber && character.isNumber || last.isLetter && character.isLetter) {
                out.append(" ")
            }
            out.append(character)
            separated = false
        }
        while let end = out.last, "。.!?".contains(end) { out.removeLast() }
        return out
    }

    private static func normalizeWordOrder(_ s: String) -> String {
        var out = s.trimmingCharacters(in: .whitespacesAndNewlines)
        out = out.replacingOccurrences(of: "，", with: ",")
        out = out.components(separatedBy: .whitespacesAndNewlines).joined()
        return out
    }

    /// Public accessor so the matching question UI can validate pairs live
    /// against the exact same parse the grader uses.
    static func matchingPairs(_ s: String) -> [String: String] {
        parseMatchingAnswer(s)
    }

    private static func parseMatchingAnswer(_ s: String) -> [String: String] {
        let cleaned = folded(s).filter { !$0.isWhitespace }
        var map: [String: String] = [:]
        for pair in cleaned.split(separator: ",", omittingEmptySubsequences: false) {
            let parts = pair.split(separator: "-", omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return [:] }
            let key = parts[0].uppercased()
            guard map[key] == nil else { return [:] }
            map[key] = String(parts[1])
        }
        return map
    }
}

/// Rendering variants preserve the original item ID, feedback, and SRS history.
/// Only specialize items whose answer can be encoded without changing its meaning.
enum PracticeMode: String, CaseIterable {
    case original, compass, punctuation, singleTile, numberPicture, numberRecall, comparison, counters, placeValue, equalSums, spelling, characters, cloze, listenPairs

    var title: String? {
        switch self {
        case .original: return nil
        case .numberPicture: return nil
        case .compass: return "在方向盘上找一找"
        case .punctuation: return "填上正确的标点"
        case .singleTile: return "把答案放进方格"
        case .numberRecall: return "先算一算"
        case .comparison: return "比较大小"
        case .counters: return "摆出对应的数量"
        case .placeValue: return "按数位组数"
        case .equalSums: return "找出两个等值算式"
        case .spelling: return "拼出单词"
        case .characters: return "连字成词"
        case .cloze: return "选词填空"
        case .listenPairs: return "听音配对"
        }
    }
}

extension Question {
    var practiceMode: PracticeMode {
        if CampusScene(question: self) != nil { return .original }
        switch type {
        case .choice:
            guard (2...4).contains(options.count), Grade.correctChoiceLetter(question: self) != nil else { break }
            if numberTask?.visual.usable == true { return .numberPicture }
            if Set(options) == ["东", "南", "西", "北"] { return .compass }
            if comparisonSides != nil { return .comparison }
            if question.contains("标点"), blankParts?.count == 2,
               options.allSatisfy({ ["。", "！", "？", "，", "、", "：", "；", "——", "……"].contains($0) }) {
                return .punctuation
            }
            if options.allSatisfy({ $0.count == 1 && $0.first?.isLetter == true }),
               Set(options.map(Grade.normalize)).count == options.count,
               question.range(of: "字谜|谜底|象形字|意符|字母|发音|韵母|拼音|声母|哪个音", options: .regularExpression) != nil {
                return .singleTile
            }
            // Alternate making sets with recognizing them on consecutive early counting items.
            if (!id.isMultiple(of: 2) || question.contains("几天")), let counts = counterValues, Set(counts).count == counts.count,
               question.range(of: "几个|几颗|几只|几天|用几块|多少|一共|表示|正好够|哪组圆点", options: .regularExpression) != nil,
               question.range(of: "不可能|不能|下列|最大|最小|哪些|错误|至少|最多", options: .regularExpression) == nil {
                return .counters
            }
            if let slots = blankParts, slots.count == 2,
               options.allSatisfy({ !$0.isEmpty && $0.count <= 10 && !$0.contains("$") }),
               !question.contains("$"), !question.contains("下列"), !question.contains("标点"),
               !options.contains("第1层") { return .cloze }
            // Only hide choices when the question asks for a unique count or result.
            let directCount = question.range(of: "一共有多少|有几个元素|共有几[个只本]", options: .regularExpression) != nil
            if (id % 3 != 0 || directCount), (counterValues == nil || question.contains("元素")), options.allSatisfy({ Self.wholeNumber($0).map(String.init) == $0 }),
               Set(options).count == options.count,
               question.range(of: "多少|一共|还剩|等于几|结果是|得数是|有几[个只颗条本支辆人张]", options: .regularExpression) != nil,
               question.range(of: "选|哪|可能|错误|下列|不正确|以下|无法|估计|大约|最接近|任选|约是|约等|近似|几个数|[A-D][.、]", options: .regularExpression) == nil,
               !question.contains("●"), !question.contains("★") { return .numberRecall }
        case .calculation, .fillBlank, .wordProblem:
            guard let n = Int(answer), String(n) == answer else { break }
            if type == .calculation, id.isMultiple(of: 2), (3...18).contains(n),
               question.range(of: "[+＋×÷−－-]", options: .regularExpression) != nil,
               question.range(of: "计算|口算|= *□", options: .regularExpression) != nil,
               question.range(of: "组成|填写|只写|分子|分母|方程|填入", options: .regularExpression) == nil { return .equalSums }
            if (21...999).contains(n), !id.isMultiple(of: 3), !question.contains("按顺序") { return .placeValue }
        case .fillBlankText:
            if answer.range(of: "^[A-Za-z]{3,10}$", options: .regularExpression) != nil,
               !question.localizedCaseInsensitiveContains(answer) { return .spelling }
            if answer.range(of: "^[一-龥]{2,6}$", options: .regularExpression) != nil,
               Set(answer).count > 1, !question.contains(answer) { return .characters }
        case .matching:
            let count = options.count / 2
            // Letter strings also represent geometry labels, word patterns,
            // calculator keys and pinyin. Never hide those as English audio.
            if (2...5).contains(count), count * 2 == options.count,
               question.range(of: "拼音|韵母|声母|音节", options: .regularExpression) == nil,
               options.prefix(count).contains(where: { $0.contains(where: \.isLowercase) }),
               options.prefix(count).allSatisfy({ $0.range(of: "^[A-Za-z][A-Za-z ']{1,23}$", options: .regularExpression) != nil }),
               options.suffix(count).allSatisfy({ $0.range(of: "[一-龥]", options: .regularExpression) != nil }),
               Set(options.prefix(count).map { $0.lowercased() }).count == count { return .listenPairs }
        default: break
        }
        return .original
    }

    static func wholeNumber(_ value: String) -> Int? {
        guard !value.isEmpty, value.count <= 6 else { return nil }
        var n = 0
        for char in value {
            guard char.isNumber, let digit = char.wholeNumberValue, digit < 10,
                  char.isASCII || ("０"..."９").contains(char) else { return nil }
            n = n * 10 + digit
        }
        return n
    }

    var comparisonSides: [String]? {
        guard Set(options.map(Grade.normalize)).isSuperset(of: ["<", ">", "="]) else { return nil }
        if let plain = question.range(of: #"\$[0-9]+\s*_{2,}\s*[0-9]+\$"#, options: .regularExpression) {
            return question[plain].dropFirst().dropLast().split(separator: "_").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        guard let pair = question.range(of: #"[0-9]+(?:[＋+－−/-][0-9]+)*\s*(?:[○〇]|（\s*）)\s*[0-9]+(?:[＋+－−/-][0-9]+)*"#, options: .regularExpression),
              !question.contains("."), !question.contains("$"), !question.contains("×"), !question.contains("÷") else { return nil }
        let parts = String(question[pair]).replacingOccurrences(of: #"[○〇]|（\s*）"#, with: "|", options: .regularExpression).components(separatedBy: "|")
        return parts.count == 2 ? parts : nil
    }

    var counterValues: [Int]? {
        let values = options.map { $0.prefix(while: { $0.isNumber }) }
        if options.allSatisfy({ (1...10).contains($0.count) && $0.allSatisfy { $0 == "●" } }) {
            return options.map(\.count)
        }
        let units = Set(zip(options, values).map { String($0.dropFirst($1.count)) })
        guard units.count == 1, let unit = units.first,
              ["", "个", "只", "颗", "块", "颗珠子", "块积木", "个松果", "天", "支"].contains(unit.trimmingCharacters(in: .whitespaces)),
              values.allSatisfy({ (1...10).contains(Int($0) ?? 0) }) else { return nil }
        return values.compactMap { Int($0) }
    }

    var blankParts: [String]? {
        let marked = question.replacingOccurrences(of: #"[（(]\s*_*\s*[)）]|_{2,}"#, with: "▢", options: .regularExpression)
        return marked.contains("▢") ? marked.components(separatedBy: "▢") : nil
    }

    /// Reproducible across redraws and rotations, with separate IDs for repeated letters.
    var spellingBank: [String] {
        let letters = answer.map(String.init)
        let pool = practiceMode == .spelling ? "aerioustln" : "山水日月风花春秋云雨"
        var bank = letters + pool.map(String.init).filter { !letters.contains($0) }.prefix(2)
        var state = UInt64(truncatingIfNeeded: id)
        for i in bank.indices.reversed() where i > 0 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            bank.swapAt(i, Int((state >> 32) % UInt64(i + 1)))
        }
        if bank.prefix(letters.count).elementsEqual(letters) { bank.reverse() }
        return bank
    }

    struct Sum: Hashable {
        let a: Int
        let b: Int
        var total: Int { a + b }
        var label: String { "\(a) + \(b)" }
    }

    var sumChoices: [Sum] {
        guard let n = Int(answer), (3...18).contains(n) else { return [] }
        var cards = [Sum(a: 1, b: n - 1), Sum(a: 2, b: n - 2),
                     Sum(a: 1, b: n), Sum(a: 2, b: n - 3)]
        let offset = Int(id.magnitude % 4)
        cards = Array(cards.dropFirst(offset) + cards.prefix(offset))
        if id % 3 == 0 { cards.swapAt(1, 2) }
        if (id / 4).isMultiple(of: 2) { cards.swapAt(0, 3) }
        return cards
    }
}

/// Keeps the original order of first attempts, including linked reading items.
/// Always plan from the full lesson, so a resume doesn't change an exercise.
enum LessonRhythm {
    static func eliminationIDs(_ questions: [Question], exam: Bool = false) -> Set<Int> {
        var ids = Set<Int>()
        var consecutive = 0
        for q in questions {
            guard q.type == .choice, q.practiceMode == .original else { consecutive = 0; continue }
            consecutive += 1
            guard consecutive >= 4 else { continue }
            // Unit challenges often compare short measurements or several
            // candidate counts. Keep every option visible and reversible.
            let quantities = exam && q.options.allSatisfy {
                $0.range(of: #"^(?:[0-9]{1,4}\s*(?:个|朵|颗|只|层|块|厘米|米)?|厘米|米|小时)$"#,
                         options: .regularExpression) != nil
            }
            guard (3...4).contains(q.options.count),
                  Set(q.options.map(Grade.normalize)).count == q.options.count,
                  q.options.allSatisfy({ !$0.isEmpty && $0.count <= 65 }),
                  Grade.correctChoiceLetter(question: q) != nil,
                  !q.options.contains("第1层"),
                  quantities || q.options.contains(where: { $0.count >= 3 }) ||
                      q.options.allSatisfy({ $0.range(of: #"^[一-龥]{2}$"#, options: .regularExpression) != nil }),
                  q.question.range(of: "拼成|拼图|屋顶|选出所有|多选", options: .regularExpression) == nil else { continue }
            ids.insert(q.id)
            consecutive = 0
        }
        return ids
    }

    static func retryPosition(after index: Int, count: Int, exam: Bool) -> Int {
        exam ? count : min(index + 3, count)
    }
}

/// Elimination is reversible, and never looks at the correct answer.
struct EliminationState {
    let count: Int
    private(set) var removed = Set<Int>()

    var survivor: Int? {
        guard removed.count == count - 1 else { return nil }
        return (0..<count).first { !removed.contains($0) }
    }
    var answer: String {
        guard let survivor, let letter = UnicodeScalar(65 + survivor) else { return "" }
        return String(letter)
    }
    mutating func toggle(_ i: Int) {
        guard (0..<count).contains(i) else { return }
        if removed.contains(i) { removed.remove(i) }
        else if survivor == nil { removed.insert(i) }
    }
}
