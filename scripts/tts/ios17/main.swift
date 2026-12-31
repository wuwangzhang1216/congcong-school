import Foundation

// We do not link the views or persist any user state. The app's Codable
// models and all teaching / text-selection logic are compiled unchanged.
struct PathMapNode { var id: String; var unitTitle: String }
struct PandaActivity: Codable, Hashable { let day: String }

struct Line: Codable, Hashable {
    let text: String
    let lang: String
    let book: String
    let reason: String
    var key: String { lang + "\t" + text }
}

let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
let input = base.appendingPathComponent("input/books")
let resources = base.appendingPathComponent("../../apps/mobile/ChinaTextbookStudy/Resources")
let decoder = JSONDecoder()
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys,.withoutEscapingSlashes]
var rows = [Line]()
var stats = [String:Int]()
var bookID = ""

func need(_ text: String, _ reason: String, path: String? = nil, lang: String? = nil) {
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    if let path, !path.isEmpty { stats["withClip." + reason, default: 0] += 1; return }
    let english = text.range(of: #"\p{Han}"#, options: .regularExpression) == nil && text.range(of: "[A-Za-z]", options: .regularExpression) != nil
    rows.append(Line(text: text, lang: lang ?? (english ? "en" : "zh"), book: bookID, reason: reason))
}

func question(_ q: Question, _ kind: String, extras: Bool = true) {
    stats[kind, default: 0] += 1
    need(q.question, kind + ".question", path: q.audio?.question)
    need(q.explanation, kind + ".feedback", path: q.audio?.explanation)
    let paths = q.audio?.options ?? []
    for (i, option) in q.options.enumerated() {
        need(option, kind + ".option", path: paths.indices.contains(i) ? paths[i] : nil)
    }
    let steps = StudyCoach.steps(q)
    for (index, step) in steps.enumerated() { need(step, kind + (index == 0 ? ".cue" : ".hint")) }
    if let hint = StudyCoach.authored(q) { need(hint, kind + ".retry") }
    if let task = q.numberTask { for hint in task.hints { need(hint, kind + ".picture") } }
    if extras {
        for hard in [true,false] {
            if let copy = StudyPlan.arithmetic(q, harder: hard) { question(copy, "variant", extras: false) }
        }
    }
}

func lesson(_ source: Lesson) {
    let l = CampusScene.lesson(source, resuming: nil)
    if let k = l.knowledge {
        let hint = LessonPreview.hint(for: l, knowledge: k)
        need(hint.text, "intro", path: hint.audio)
        need(k.point, "guide.point", path: k.audio?.point)
        need(k.coreConcept, "guide.concept", path: k.audio?.coreConcept)
        need(k.tips, "guide.tips", path: k.audio?.tips)
        need(k.keyFormula, "guide.formula", path: k.audio?.keyFormula)
        let paths = k.audio?.commonMistakes ?? []
        for (i,t) in k.commonMistakes.enumerated() { need(t, "guide.mistake", path: paths.indices.contains(i) ? paths[i] : nil) }
    }
    // Legacy resumable sessions also retain their original first-lesson tasks.
    for (a,b) in zip(source.questions, l.questions) {
        question(a, "lesson")
        if a != b { question(b, "campus") }
    }
}

func read<T: Decodable>(_ type: T.Type, _ url: URL) throws -> T {
    do { return try decoder.decode(type, from: Data(contentsOf: url)) }
    catch { print("Cannot read \(url.path): \(error)"); throw error }
}

let books = try FileManager.default.contentsOfDirectory(at: input, includingPropertiesForKeys: nil)
    .filter { !$0.lastPathComponent.hasPrefix(".") }.sorted {$0.path < $1.path}
guard books.count == 97 else { fatalError("Expected 97 books") }
for dir in books {
    bookID = dir.lastPathComponent
    let lessons = try FileManager.default.contentsOfDirectory(at: dir.appendingPathComponent("lessons"), includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "json" }.sorted {$0.path < $1.path}
    for url in lessons { lesson(try read(Lesson.self, url)) }
    let stories = dir.appendingPathComponent("stories.json")
    if FileManager.default.fileExists(atPath: stories.path) {
        for story in try read(BookStories.self, stories).stories {
            for sentence in story.sentences { need(sentence.text, "story.sentence", path: sentence.audio) }
            for q in story.questions { question(q.practiceQuestion, "story") }
        }
    }
    let passages = dir.appendingPathComponent("passages.json")
    if FileManager.default.fileExists(atPath: passages.path) {
        for p in try read(BookPassages.self, passages).passages {
            for sentence in p.sentences { need(sentence.text, "passage.sentence", path: sentence.audio) }
        }
    }
}
bookID = "g1up"
for q in try read([Question].self, resources.appendingPathComponent("number-workshop.json")) { question(q,"workshop") }
let reasons = Dictionary(grouping: rows, by: \.reason)
for (key,g) in reasons {
    stats["requests." + key] = g.count
    stats["distinct." + key] = Set(g.map(\.key)).count
}
func priority(_ r: Line) -> Int {
    if r.reason == "intro" || r.reason.hasPrefix("campus.") || r.reason.hasSuffix(".cue") { return 0 }
    if r.reason.hasPrefix("workshop.") { return 1 }
    if r.book == "g1up-2026" || r.book == "g1up" || r.book.hasSuffix("-g3up-hujiao-2026") || r.book == "g3up-beishida-2026" { return 2 }
    return 3
}
var unique = Set<String>()
var content = Data()
var promptIndex = Data()
var byBook = [String:Set<String>]()
for row in rows.sorted(by: { priority($0) < priority($1) }) {
    if byBook[row.book, default: []].insert(row.key).inserted {
        promptIndex.append(try encoder.encode(row))
        promptIndex.append(0x0A)
    }
    if unique.insert(row.key).inserted {
        content.append(try encoder.encode(row))
        content.append(0x0A)
    }
}
stats["books"] = books.count
stats["requests"] = rows.count
stats["distinct"] = unique.count
stats["uniqueByBookTotal"] = byBook.values.map(\.count).reduce(0,+)
try promptIndex.write(to: base.appendingPathComponent("by-book.jsonl"), options: .atomic)
try content.write(to: base.appendingPathComponent("generated.jsonl"), options: .atomic)
encoder.outputFormatting.insert(.prettyPrinted)
let info = try encoder.encode(stats)
try info.write(to: base.appendingPathComponent("generated-stats.json"), options: .atomic)
print(String(decoding: info, as: UTF8.self))
