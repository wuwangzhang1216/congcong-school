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

    static func main() throws {
        let fm = FileManager.default
        let catalog = SchoolNarration.Catalog(root: URL(fileURLWithPath: CommandLine.arguments[1]), cache: nil)
        let decoder = JSONDecoder()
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
                precondition(row.id == catalog.promptID(row.text, language: row.lang), row.id)
                precondition(row.id == catalog.promptID(row.text, language: nil), row.id)
                keys += 1
            }
        }
        let stats = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "catalog.json"))) as! [String: Any]
        precondition(revised == stats["documents"] as? Int && sites == stats["replacements"] as? Int && keys == stats["prompts"] as? Int)
        let audit = ["files": files, "revised": revised, "replacements": sites, "promptKeys": keys]
        let data = try JSONEncoder().encode(audit)
        try data.write(to: URL(fileURLWithPath: "swift-checked.json"))
        print(String(decoding: data, as: UTF8.self))
    }
}
