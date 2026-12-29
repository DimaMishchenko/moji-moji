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
}

let languages = CommandLine.arguments.dropFirst()
guard let locale = languages.first else { throw CocoaError(.fileReadUnknown) }
let dictionary = try EmojiDictionary(locale: locale, fallbacks: Array(languages.dropFirst()))
let decoder = JSONDecoder()
var count = 0

while let line = readLine() {
  let probe = try decoder.decode(Probe.self, from: Data(line.utf8))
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
