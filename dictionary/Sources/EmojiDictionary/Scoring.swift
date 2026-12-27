import Foundation

typealias Scores = [Int: Hit]
typealias Surface = (String) -> String

struct Hit: Sendable {
  var score: Double
  var kind: String
  var match: String
  var via: String? = nil
  var order = 0
}

struct Ranked: Sendable {
  var id: Int
  var score: Double
  var kind: String
  var match: String
  var via: String?
  var family: Int
  var terms: [String] = []
  var coverage: Double = 0
  var strong = false
  var exact = false

  static func precedes(_ left: Ranked, _ right: Ranked) -> Bool {
    left.score == right.score ? left.id < right.id : left.score > right.score
  }
}

let points: [String: Double] = [
  "name": 140, "regionName": 122, "namePart": 131, "shortened": 106, "condensed": 104,
  "alias": 134, "usage": 126, "sense": 120, "technical": 121, "slang": 114, "visual": 121,
  "intent": 116, "keyword": 116, "regionKeyword": 111, "shortcode": 109, "related": 116,
  "place": 99, "endonym": 122
]

let visualModifiers = pigments.union([
  "one", "two", "three", "four", "five", "wide", "small", "up", "down", "left", "right",
  "across", "closed", "open", "together"
])

func best(
  _ scores: inout Scores, _ id: Int, _ score: Double, _ kind: String, _ match: String,
  _ via: String? = nil
) {
  let previous = scores[id]
  if score > (previous?.score ?? 0) {
    scores[id] = Hit(
      score: score, kind: kind, match: match, via: via, order: previous?.order ?? scores.count)
  }
}

func unique<T: Hashable>(_ items: [T]) -> [T] {
  var seen = Set<T>()
  return items.filter { seen.insert($0).inserted }
}

func nativeWords(_ written: String, _ normalized: String) -> Surface {
  guard written != normalized else { return { $0 } }
  let tokens = normalized.spaceSeparatedWords
  let forms = written.spaceSeparatedWords
  return { term in
    if term == normalized { return written }
    var position = 0
    var result: [String] = []
    for token in term.spaceSeparatedWords {
      guard let index = tokens[position...].firstIndex(of: token), forms.indices.contains(index)
      else { return term }
      result.append(forms[index])
      position = index + 1
    }
    return result.joined(separator: " ")
  }
}
