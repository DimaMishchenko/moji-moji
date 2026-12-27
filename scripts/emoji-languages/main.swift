import Foundation

extension Bundle {
  static let module = Bundle(path: CommandLine.arguments[1]) ?? .main
}

let languages = EmojiDictionary.availableLanguages
precondition(!languages.isEmpty && languages.count <= EmojiLanguageHints.languageBits)
var languagesByWord: [UInt64: UInt64] = [:]
var direct: [String: (rank: Double, languages: UInt64)] = [:]
for (index, code) in languages.enumerated() {
  let pack = try SearchPack.load(locale: code)
  let bit = UInt64(1) << index
  let terms = Set(pack.parts.keys)
    .union(pack.exact.keys)
    .union(pack.lemmas.keys)
    .union(pack.spellings.keys)
    .union(pack.appearance.words.keys)
    .union(pack.topics.labels.keys)
    .union(pack.regional.values.flatMap(\.keys))
  for term in terms {
    let words = term.split(separator: " ")
    for word in words where word.utf8.count >= 2 {
      languagesByWord[EmojiLanguageHints.fingerprint(String(word)), default: 0] |= bit
    }
    guard pack.exact.contains(term) || pack.spellings[term] != nil else { continue }
    let rank =
      pack.exact.range(of: term)?
      .map { row in
        let kind = pack.kinds[Int(pack.exact.fields[row])]
        return points[kind, default: 0] + Double(pack.exact.scores[row])
      }
      .max() ?? 0
    let previous = direct[term] ?? (rank: 0, languages: UInt64(0))
    if rank >= previous.rank {
      direct[term] = (rank, rank > previous.rank ? bit : previous.languages | bit)
    }
  }
}

for (term, match) in direct where !term.contains(" ") {
  languagesByWord[EmojiLanguageHints.fingerprint(term)] = match.languages
}
let wordIndex = languagesByWord
for (phrase, match) in direct where phrase.contains(" ") {
  let inferred = EmojiLanguageHints.likelyLanguages(phrase.split(separator: " ")) {
    wordIndex[EmojiLanguageHints.fingerprint($0), default: 0]
  }
  guard inferred != match.languages else { continue }
  languagesByWord[EmojiLanguageHints.fingerprint(phrase), default: 0] |= match.languages
}

let output = languagesByWord.map { $0.key | $0.value }.sorted().map(\.littleEndian)
var data = EmojiLanguageHints.header(languages)
output.withUnsafeBytes { data.append(contentsOf: $0) }
try data.write(to: URL(fileURLWithPath: CommandLine.arguments[2]), options: .atomic)
print("\(languagesByWord.count) hints, \(languages.count) languages")
