import Foundation

/// Run the iOS decoder and grader against every delivered story, including a negative control per question.
@main
struct ReadingAudit {
    static func main() throws {
        var types = [String: Int]()
        var ids = Set<String>()
        for file in CommandLine.arguments.dropFirst() {
            let library = try JSONDecoder().decode(BookStories.self, from: Data(contentsOf: URL(fileURLWithPath: file)))
            for story in library.stories {
                precondition(story.bookId == library.bookId && story.subject == library.subject)
                precondition(ids.insert(story.id).inserted && !story.sentences.isEmpty)
                for (offset, item) in story.questions.enumerated() {
                    let q = item.practiceQuestion
                    let tag = "\(story.id) #\(q.id)"
                    precondition(q.id == offset + 1 && q.type.rawValue == item.type, tag)
                    precondition(!(item.evidenceSentenceIndices ?? []).isEmpty, tag)
                    precondition(item.evidenceSentenceIndices!.allSatisfy { (1...story.sentences.count).contains($0) }, tag)
                    let bad: String
                    switch q.type {
                    case .choice:
                        precondition(Grade.correctChoiceLetter(question: q) == q.answer, tag)
                        bad = q.answer == "A" ? "B" : "A"
                    case .trueFalse:
                        bad = q.answer == "对" ? "错" : "对"
                    case .matching:
                        precondition(Grade.matchingPairs(q.answer).count == 4 && q.options.count == 8, tag)
                        bad = "A-1,B-2,C-3,D-4"
                    case .wordOrder: bad = q.options.joined(separator: ",")
                    case .fillBlankText: bad = "答案不符xxx"
                    case .fillBlank: bad = q.answer == "777777777" ? "3" : "777777777"
                    default: fatalError(tag)
                    }
                    precondition(Grade.gradeAnswer(question: q, userAnswer: q.answer), tag)
                    precondition(!Grade.gradeAnswer(question: q, userAnswer: bad), tag)
                    types[item.type, default: 0] += 1
                }
            }
        }
        print(ids.count, types.values.reduce(0,+), types)
    }
}
