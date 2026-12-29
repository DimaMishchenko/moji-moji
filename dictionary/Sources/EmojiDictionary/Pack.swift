struct PackEntry: Sendable {
  let emoji: String
  var name: String
  let base: Int
  let subgroup: String
  let version: String
  let series: String?
  let common: Double
  let family: Int?
}

struct PackTopics: Sendable {
  let labels: [String: String]
  let members: [String: [Int]]
}

struct PackAppearance: Sendable {
  let words: [String: String]
  let members: [String: [[Int]]]
}

struct FlagPattern: Sendable {
  let id: Int
  let palette: [String]
  let symbols: [String]
  let details: [String: [String]]
  let counts: [Int]
  let weight: Double
}

struct FlagDesign: Sendable {
  let words: [String: [String]]
  let exceptions: [String: [String]]
  let longest: Int
  let after: Bool
  let patterns: [FlagPattern]
}

struct WordSpellings: Sendable {
  let choices: [String: Int]
  let phrases: [Int: [Int]]
}

struct TextSymbolPack: Sendable {
  let entries: [EmojiEntry]
  let traditional: [String]
  let notation: [String: [Int]]
  let index: PostingIndex
}

struct SearchPack: Sendable {
  let locale: String
  let revision: String
  let unicode: String
  let kinds: [String]
  let groups: [String: String]
  let entries: [PackEntry]
  let codes: [String: Int]
  let emoticons: [String: Int]
  let symbols: [String: Int]
  let keycaps: [String: Int]
  let aliases: [String: [Int]]
  let explicit: [String: [Int]]
  let completions: [String: [Int]]
  let profiles: [[Int?]]
  let regional: [String: [String: [Int]]]
  let context: [String]
  let tones: [(String, String)]
  let fillers: [String]
  let negators: [String]
  let negativeSpellings: [String]
  let descriptors: [String]
  let frames: [[String]]
  let topics: PackTopics
  let appearance: PackAppearance
  let notation: [String: [Int]]
  let han: [String: String]?
  let markers: [[(String, Bool)]]
  let flagNames: [String: Int]
  let design: FlagDesign
  let qualifiers: [(String, Int)]
  let parents: [String: String]
  let titles: [String: [(Int, String)]]
  let spellings: [String: [Int]]
  let lemmas: [String: String]
  let phrasings: [String: [(String, [String], [String])]]
  let tightNames: [String: [String]]
  let nearby: [Int: [Int]]
  let wordSpellings: WordSpellings?
  let exact: PostingIndex
  let parts: PostingIndex
  let textSymbols: TextSymbolPack
}

struct PackNote: Sendable, Decodable {
  let text: String
  let references: [String]
}

struct PackDetails: Sendable, Decodable {
  let details: [String: [String]]
  let sources: [String: [String]]
  let note: PackNote?
  let regionalNotes: [String: PackNote]
  let regionalTerms: [String: [String]]
}
