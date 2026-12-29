import EmojiDictionary
import Foundation

struct Probe: Decodable {
  let query: String
  let expected: [EmojiSearchResult]
  let limit: Int?
  let tone: String?
  let maxVersion: Double?
  let prefix: Bool?
  let fuzzy: Bool?
  let includeSensitive: Bool?
  let scope: EmojiSearchOptions.Scope?
  let kaomoji: FaceResults?
}

struct FaceResults: Decodable {
  let texts: [String]
  let isCatalog: Bool
  let isExplicit: Bool
  let unscopedQuery: String
}

let languages = CommandLine.arguments.dropFirst()
guard let locale = languages.first else { throw CocoaError(.fileReadUnknown) }
let dictionary = try EmojiDictionary(locale: locale, fallbacks: Array(languages.dropFirst()))
let decoder = JSONDecoder()
var faces: KaomojiDictionary?
var count = 0

while let line = readLine() {
  let probe = try decoder.decode(Probe.self, from: Data(line.utf8))
  if let expected = probe.kaomoji {
    if faces == nil { faces = try KaomojiDictionary(locale: locale) }
    let subject = faces?.unscopedQuery(probe.query)
    guard subject?.utf8.elementsEqual(expected.unscopedQuery.utf8) == true else {
      print(locale, probe.query, "expected subject", expected.unscopedQuery, "got", subject ?? "")
      exit(1)
    }
    let result = faces?
      .search(
        probe.query, prefix: probe.prefix ?? true, includeSensitive: probe.includeSensitive ?? true)
    guard let result, result.isCatalog == expected.isCatalog,
      result.isExplicit == expected.isExplicit,
      result.entries.elementsEqual(expected.texts, by: { $0.text.utf8.elementsEqual($1.utf8) })
    else {
      print(
        locale, probe.query, expected.texts.prefix(5), result?.entries.prefix(5).map(\.text) ?? [])
      exit(1)
    }
    count += 1
    continue
  }
  let options = EmojiSearchOptions(
    limit: probe.limit ?? 6, prefix: probe.prefix ?? true, fuzzy: probe.fuzzy ?? true,
    maxVersion: probe.maxVersion ?? .infinity, tone: probe.tone ?? "",
    includeSensitive: probe.includeSensitive ?? true, scope: probe.scope ?? .all)
  let results = dictionary.search(probe.query, options: options)
  guard results == probe.expected else {
    let actual = try JSONEncoder().encode(results)
    print(languages.joined(separator: ", "), line, String(decoding: actual, as: UTF8.self))
    exit(1)
  }
  count += 1
}
print(count)
