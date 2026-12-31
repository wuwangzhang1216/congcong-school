import Foundation

struct PathMapNode { var id: String; var unitTitle: String }
struct PandaActivity: Codable, Hashable { let day: String }

@main
struct CheckVoices {
    struct Prompt: Decodable {
        let text: String
        let lang: String
        let id: String
    }

    struct Corrections: Decodable {
        struct Field: Decodable {
            let file: String
            let idx: [String]
            let clip: String
            let display: String?
        }
        let paths: [Field]
        let prompts: [String: String]
        let extra: Int
    }

    static func main() throws {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let decoder = JSONDecoder()
        let delta = CommandLine.arguments.count > 2 ? URL(fileURLWithPath: CommandLine.arguments[2]) : nil
        let catalog = SchoolNarration.Catalog(root: root, cache: nil, corrections: delta)
        let original = SchoolNarration.Catalog(root: root, cache: nil)
        let checks = try delta.map { _ in
            try decoder.decode(Corrections.self, from: Data(contentsOf: URL(fileURLWithPath: "reading-checks.json")))
        }
        var fields = Dictionary(grouping: checks?.paths ?? [], by: { $0.file })
        var extraDocuments = 0, patchedPrompts = 0
        func value(_ object: Any, path: [String]) -> String? {
            var item: Any = object
            for part in path {
                if let dict = item as? [String: Any], let v = dict[part] { item = v }
                else if let arr = item as? [Any], let i = Int(part), arr.indices.contains(i) { item = arr[i] }
                else { return nil }
            }
            return item as? String
        }
        var revised = 0, sites = 0, keys = 0, files = 0
        func count(_ object: Any) -> Int {
            if let d = object as? [String: Any] { return d.values.reduce(0) { $0 + count($1) } }
            if let a = object as? [Any] { return a.reduce(0) { $0 + count($1) } }
            if let s = object as? String, s.hasPrefix("/audio/edge17/") {
                precondition(catalog.contains(path: s), s)
                return 1
            }
            return 0
        }
        for case let doc as String in fm.enumerator(atPath: "input/books")! where doc.hasSuffix(".json") {
            try autoreleasepool {
                let raw = try Data(contentsOf: URL(fileURLWithPath: "input/books/" + doc))
                let data = catalog.applyingCorrections(to: raw)
                if let changes = fields.removeValue(forKey: "books/" + doc) {
                    let before = original.applyingCorrections(to: raw)
                    if before == raw { extraDocuments += 1 }
                    let json = try JSONSerialization.jsonObject(with: data)
                    for field in changes {
                        let path = "/audio/edge17/" + field.clip + ".m4a"
                        precondition(value(json, path: field.idx) == path, doc)
                        precondition(catalog.verifiedReplacement(path) == true, doc)
                        if let display = field.display {
                            let text = Array(field.idx.dropLast(2)) + ["explanation"]
                            precondition(value(json, path: text) == display, doc)
                        }
                    }
                }
                if data != raw {
                    revised += 1
                    sites += count(try JSONSerialization.jsonObject(with: data))
                }
                if doc.hasSuffix("/stories.json") {
                    _ = try decoder.decode(BookStories.self, from: data)
                } else if doc.hasSuffix("/passages.json") {
                    _ = try decoder.decode(BookPassages.self, from: data)
                } else {
                    _ = try decoder.decode(Lesson.self, from: data)
                }
                files += 1
            }
        }
        for line in try String(contentsOfFile: "generated.plan", encoding: .utf8).split(separator: "\n") {
            try autoreleasepool {
                let row = try decoder.decode(Prompt.self, from: Data(line.utf8))
                let text = row.text.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                let updated = checks?.prompts[row.lang + "|" + text]
                if let updated {
                    patchedPrompts += 1
                    precondition(catalog.verifiedReplacement("/audio/edge17/" + updated + ".m4a") == true)
                }
                let expected = updated ?? row.id
                precondition(expected == catalog.promptID(row.text, language: row.lang), row.id)
                precondition(expected == catalog.promptID(row.text, language: nil), row.id)
                keys += 1
            }
        }
        let stats = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "catalog.json"))) as! [String: Any]
        precondition(fields.isEmpty && patchedPrompts == (checks?.prompts.count ?? 0))
        precondition(revised - extraDocuments == stats["documents"] as? Int)
        precondition(sites - (checks?.extra ?? 0) == stats["replacements"] as? Int)
        precondition(keys == stats["prompts"] as? Int)
        let audit = ["files": files, "revised": revised, "replacements": sites, "promptKeys": keys]
        let data = try JSONEncoder().encode(audit)
        try data.write(to: URL(fileURLWithPath: "swift-checked.json"))
        print(String(decoding: data, as: UTF8.self))
    }
}
