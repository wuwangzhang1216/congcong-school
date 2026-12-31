#!/bin/bash
# Run the same routing and grading code as iOS against the local lesson corpus.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app=apps/mobile/ChinaTextbookStudy
cat >"$work/main.swift" <<'SWIFT'
import Foundation

struct Items: Decodable { let questions: [Question] }
let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CSTF_BOOKS"] ?? "apps/web/public/data/books")
let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)!
let libraryURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CSTF_WORKSHOP"] ?? "apps/mobile/ChinaTextbookStudy/Resources/number-workshop.json")
let workshop = try JSONDecoder().decode([Question].self, from: Data(contentsOf: libraryURL))
precondition(workshop.count == 18 && Set(workshop.map(\.id)).count == 18)
var verifiedWorkshop = Set<Int>()
var counts: [String: Int] = [:]
var original: [String: Int] = [:]
var lessons = 0, changed = 0
var remaining = [String](), remainingExams = [String]()
var sourceRuns = 0, previousRuns = 0, currentRuns = 0
var previousChoices = 0, currentChoices = 0, examRuns = 0
var providedHints = 0, safeHints = 0, guidedQuestions = 0
func longRuns(_ flags: [Bool]) -> Int {
    flags.split(separator: false).filter { $0.count >= 5 }.count
}
for case let file as URL in files where file.path.contains("/lessons/") && file.pathExtension == "json" {
    let questions = try JSONDecoder().decode(Items.self, from: Data(contentsOf: file)).questions
    lessons += 1
    let modes = questions.map(\.practiceMode)
    let exam = file.lastPathComponent.hasSuffix("-exam.json")
    let elimination = LessonRhythm.eliminationIDs(questions, exam: exam)
    if !elimination.isEmpty || modes.contains(where: { $0 != .original }) { changed += 1 }
    let source = questions.map { $0.type == .choice }
    let previous = questions.map { q in
        var prior = q
        prior.numberTask = nil
        return prior.type == .choice && prior.practiceMode == .original
    }
    let current = zip(questions, modes).map { $0.type == .choice && $1 == .original && !elimination.contains($0.id) }
    sourceRuns += longRuns(source)
    previousRuns += longRuns(previous)
    currentRuns += longRuns(current)
    if exam {
        examRuns += longRuns(current)
        if longRuns(current) > 0 { remainingExams.append(file.lastPathComponent) }
    }
    else if longRuns(current) > 0 {
        remaining.append(file.lastPathComponent)
    }
    previousChoices += previous.filter { $0 }.count
    currentChoices += current.filter { $0 }.count
    for q in questions {
        let mode = q.practiceMode
        original[q.type.rawValue, default: 0] += 1
        if q.hint != nil { providedHints += 1 }
        if StudyCoach.authored(q) != nil { safeHints += 1 }
        if StudyCoach.guide(q, repeated: false, exam: exam, hearts: 4) { guidedQuestions += 1 }
        let board = elimination.contains(q.id) ? (StudyCoach.numericChoices(q) ? "quantityRail" : "elimination") : mode.rawValue
        counts[board, default: 0] += 1
        let location = "\(file.lastPathComponent) #\(q.id)"
        if let required = Grade.multiChoice(q) {
            precondition(mode == .original && !elimination.contains(q.id), location)
            for mask in 0..<(1 << q.options.count) {
                let keys = q.options.indices.filter { (mask & (1 << $0)) != 0 }.map { String(UnicodeScalar(65 + $0)!) }
                let selected = keys.reversed().joined(separator: "、")
                precondition(Grade.gradeAnswer(question: q, userAnswer: selected) == (Set(keys) == required), location)
            }
            precondition(!Grade.gradeAnswer(question: q, userAnswer: q.answer + "、A"), location)
        } else if q.type == .choice {
            precondition(Grade.correctChoiceLetter(question: q) != nil, location)
        }
        switch mode {
        case .spelling, .characters:
            var bank = q.spellingBank
            for c in q.answer {
                guard let index = bank.firstIndex(of: String(c)) else { fatalError(location) }
                bank.remove(at: index)
            }
            precondition(!bank.isEmpty, location)
        case .equalSums:
            precondition(Set(q.sumChoices).count == 4, location)
            precondition(q.sumChoices.filter { String($0.total) == q.answer }.count == 2, location)
        case .compass, .punctuation, .singleTile, .comparison, .cloze, .counters:
            if mode == .compass { precondition(Set(q.options) == ["东", "南", "西", "北"], location) }
            if mode == .punctuation { precondition(q.blankParts?.count == 2, location) }
            if mode == .singleTile { precondition(q.options.allSatisfy { $0.count == 1 }, location) }
            if mode == .comparison { precondition(q.comparisonSides?.count == 2, location) }
            let correct = q.options.indices.filter { i in
                Grade.gradeAnswer(question: q, userAnswer: String(UnicodeScalar(65 + i)!))
            }
            precondition(correct.count == 1, location)
            if mode == .counters { precondition(Set(q.counterValues ?? []).count == q.options.count, location) }
        case .listenPairs:
            let pairs = Grade.matchingPairs(q.answer)
            precondition(pairs.count * 2 == q.options.count && Set(pairs.values).count == pairs.count, location)
        case .numberRecall:
            let keyed = q.options.indices.filter { Grade.gradeAnswer(question: q, userAnswer: String(UnicodeScalar(65 + $0)!)) }
            let typed = q.options.indices.filter { Grade.gradeAnswer(question: q, userAnswer: q.options[$0]) }
            precondition(typed.count == 1 && typed == keyed, location)
        case .placeValue:
            precondition((21...999).contains(Int(q.answer) ?? 0), location)
        case .numberPicture:
            let v = q.numberTask!.visual
            let expected: String
            switch v.kind {
            case "count": expected = String(v.firstCount)
            case "compare": expected = v.firstCount == v.secondCount ? "同样多" : (v.firstCount > v.secondCount ? v.firstName : v.secondName) + "多"
            case "share": expected = v.firstCount == v.secondCount ? "刚好够" : v.firstCount > v.secondCount ? "不够" : "够，还有剩下"
            default: fatalError(location)
            }
            precondition(q.answer == expected && q.options.filter { $0 == expected }.count == 1, location)
            if file.path.contains("/g1up/lessons/"), workshop.contains(q) { verifiedWorkshop.insert(q.id) }
        case .original:
            if elimination.contains(q.id) {
                let correct = Grade.correctChoiceLetter(question: q)!
                if StudyCoach.numericChoices(q) {
                    let labels = q.options.indices.map { String(UnicodeScalar(65 + $0)!) }
                    precondition(labels.filter { Grade.gradeAnswer(question: q, userAnswer: $0) } == [correct], location)
                    continue
                }
                for kept in q.options.indices {
                    var trial = EliminationState(count: q.options.count)
                    for i in q.options.indices where i != kept { trial.toggle(i) }
                    precondition(trial.survivor == kept, location)
                    precondition(Grade.gradeAnswer(question: q, userAnswer: trial.answer) == (trial.answer == correct), location)
                }
            }
        }
    }
}
precondition(lessons > 0 && verifiedWorkshop.count == workshop.count)
let result: [String: Any] = ["remainingExamFiles": remainingExams.sorted(), "remainingRegularFiles": remaining.sorted(), "verifiedWorkshop": verifiedWorkshop.count, "lessons": lessons, "changedLessons": changed, "sourceTypes": original,
                             "sourceChoiceRuns5Plus": sourceRuns, "previousChoiceRuns5Plus": previousRuns, "currentChoiceRuns5Plus": currentRuns,
                             "currentExamRuns5Plus": examRuns, "currentRegularRuns5Plus": currentRuns - examRuns,
                             "previousDefaultChoices": previousChoices, "currentDefaultChoices": currentChoices,
                             "providedHints": providedHints, "displayableHints": safeHints, "guidedQuestions": guidedQuestions,
                             "modes": counts, "questions": counts.values.reduce(0,+)]
print(String(decoding: try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))
SWIFT
swiftc "$app/Models/CoreTypes.swift" "$app/Domain/Grade.swift" "$app/Domain/StudyCoach.swift" "$work/main.swift" -o "$work/audit"
"$work/audit"
