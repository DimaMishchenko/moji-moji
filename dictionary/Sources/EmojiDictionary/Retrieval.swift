import Foundation

private let wordSegments = regex(#"\b[^ ]+?\b"#, .useUnicodeWordBoundaries)
private let numberSequence = regex("[0-9]+ +[0-9]+ +[0-9]+")
private let singleHiragana = regex(#"^[\p{sc=Hiragana}ー]$"#)
private let hanScript = regex(#"\p{sc=Han}"#)
private let repeatedLetter = regex(#"^(.)\1+$"#)
private let selectiveIDF = 3.5
private let termScale = 31.0

extension SearchIndex {
  func splitWords(_ text: String) -> [String] {
    guard ["ja", "zh", "th", "ko"].contains(locale) else {
      return text.spaceSeparatedWords
    }
    let source = text as NSString
    return wordSegments.matches(in: text, range: text.fullRange)
      .map { source.substring(with: $0.range) }
  }
}

private func inverseFrequency(_ total: Int, _ count: Int) -> Double {
  log((Double(total) + 1) / (Double(count) + 0.5))
}

private struct Expansion {
  let form: String
  let range: Range<Int>
  let idf: Double
  let direct: [Int: String]
  let confidence: Double
}

private struct WordMatch {
  let form: String
  let value: Double
  let strength: Double
  let idf: Double
  let exact: Bool
  let kind: String?
}

private struct QueryWord {
  let expansions: [Expansion]
  let native: [Int]?

  init(_ dictionary: SearchIndex, _ word: String, _ surface: String, _ eligible: inout Set<Int>) {
    let pack = dictionary.pack
    native = word != surface && pack.han == nil ? pack.spellings[surface] : nil
    let lemma = pack.lemmas[word]
    var forms = [(word, lemma == word ? 0.94 : 1.0)]
    if let lemma, lemma != word { forms.append((lemma, 0.94)) }
    for form in variations(word, dictionary.locale)
    where form.utf16.count >= 2 && !dictionary.stop.contains(form) && form != word && form != lemma
    {
      forms.append((form, 0.8))
    }
    var expansions: [Expansion] = []
    for (form, confidence) in forms {
      guard let range = pack.parts.range(of: form) else { continue }
      let idf = inverseFrequency(pack.parts.documents, range.count)
      var direct: [Int: String] = [:]
      for (id, kind, _) in dictionary.exact(form) { direct[id] = kind }
      if idf >= selectiveIDF {
        var id = 0
        for i in range {
          id += Int(pack.parts.identifiers[i])
          if pack.parts.scores[i] != 0 { eligible.insert(id) }
        }
      } else {
        for (id, kind) in direct where isEntryName(kind) { eligible.insert(id) }
      }
      expansions.append(
        Expansion(form: form, range: range, idf: idf, direct: direct, confidence: confidence))
    }
    self.expansions = expansions
  }

  func matches(
    _ parts: PostingIndex, _ eligible: Set<Int>, _ seen: inout [UInt8], _ token: UInt8
  )
    -> (matches: [Int: WordMatch], frequency: Int)
  {
    var matches: [Int: WordMatch] = [:]
    var frequency = 0
    for expansion in expansions {
      var id = 0
      for i in expansion.range {
        id += Int(parts.identifiers[i])
        let strength = Double(parts.scores[i]) / termScale
        guard strength != 0, native?.contains(id) != false else { continue }
        if seen[id] != token {
          seen[id] = token
          frequency += 1
        }
        guard eligible.contains(id) else { continue }
        let value = strength * expansion.confidence * expansion.idf
        if value > (matches[id]?.value ?? 0) {
          matches[id] = WordMatch(
            form: expansion.form, value: value, strength: strength, idf: expansion.idf,
            exact: expansion.confidence == 1, kind: expansion.direct[id]
          )
        }
      }
    }
    return (matches, frequency)
  }
}

private func phraseSupport(
  _ dictionary: SearchIndex, _ words: [String], _ surfaceOf: Surface, _ eligible: inout Set<Int>,
  _ compact: Bool
) -> [Int: Double] {
  var boosts: [Int: Double] = [:]
  func cue(_ phrase: String, _ boost: Double) {
    guard dictionary.agreesWithSpelling(phrase, surfaceOf(phrase)) else { return }
    for (id, _, _) in dictionary.exact(phrase) {
      eligible.insert(id)
      boosts[id] = max(boosts[id] ?? 0, boost)
    }
  }
  let separator = compact ? "" : " "
  for start in words.indices.dropLast() {
    for length in 2...min(4, words.count - start) {
      cue(words[start..<(start + length)].joined(separator: separator), Double(length))
    }
    if start + 2 < words.count { cue(words[start] + separator + words[start + 2], 1.5) }
  }
  return boosts
}

private struct Candidate {
  var weight = 0.0
  var terms: [String] = []
  var strength = 0.0
  var idf = 0.0
  var exact = false
  var covers = 0.0
  var named = false
  var anchors = 0
  let phrase: Double

  mutating func add(_ hit: WordMatch, _ frequencyWeight: Double) {
    weight += hit.value
    strength = max(strength, hit.strength)
    terms.append(hit.form)
    idf = max(idf, hit.idf)
    covers += frequencyWeight
    if hit.exact { exact = true }
    if let kind = hit.kind {
      if kind != "shortcode" && kind != "place" { anchors += 1 }
      if isEntryName(kind) { named = true }
    }
  }

  func supported(
    _ dictionary: SearchIndex, _ wordCount: Int, _ hasDigits: Bool, _ coverage: Double,
    _ unknown: Int
  ) -> Bool {
    guard let word = terms.first else { return false }
    if terms.count >= 2 {
      guard Set(terms).count == terms.count else { return false }
      return phrase > 0 || weight >= 4 && idf >= selectiveIDF && coverage >= 0.25
    }
    let length = word.utf16.count
    if unknown > 1 || unknown > 0 && repeatedLetter.matches(word) { return false }
    if wordCount >= 3 && !named && (length < 5 || coverage < 0.3) { return false }
    if dictionary.descriptors.contains(word) || hasDigits { return false }
    if length < 2 || length == 2 && !hanScript.matches(word) { return false }
    if anchors > 0 { return named || idf >= selectiveIDF && (exact || strength >= 0.65) }
    return idf >= 5.3 && coverage >= 0.3 && length >= 4
      && (strength >= 0.68 || length >= 6 && strength >= 0.45)
  }

  func relevance(_ entry: PackEntry) -> Double {
    weight + max(0, phrase - 1) * 1.8 + entry.common * 0.3 + (named ? 0.6 : 0) + Double(anchors)
      * 0.7
  }
}

func retrieve(
  _ dictionary: SearchIndex, _ text: String, _ surfaceOf: Surface, _ rank: (Int, Hit) -> Ranked?
) -> [Ranked] {
  guard !text.isEmpty, text.utf16.count <= 128, !numberSequence.matches(text) else { return [] }
  let pack = dictionary.pack
  let compact = continuous(text)
  let raw = dictionary.splitWords(text)
  guard (2...20).contains(raw.count), !dictionary.onlyContext(raw, surfaceOf) else { return [] }
  let negated =
    compact
    ? pack.negators.contains { text.range(of: $0, options: .literal) != nil }
    : raw.contains(where: pack.negators.contains)
  guard !negated else { return [] }
  let words = unique(
    raw.filter { word in
      !dictionary.stop.contains(word) && !dictionary.context.contains(surfaceOf(word))
        && !word.utf8.allSatisfy { (48...57).contains($0) } && !singleHiragana.matches(word)
    })
  guard (1...10).contains(words.count) else { return [] }
  if words.count == 2 {
    let subjects = words.filter { !dictionary.descriptors.contains($0) }
    if subjects.count == 1, dictionary.exact(subjects[0]).contains(where: { isEntryName($0.kind) })
    {
      return []
    }
  }
  var eligible: Set<Int> = []
  let tokens = words.map { QueryWord(dictionary, $0, surfaceOf($0), &eligible) }
  let phrases = phraseSupport(dictionary, words, surfaceOf, &eligible, compact)
  guard !eligible.isEmpty else { return [] }
  var candidates: [Int: Candidate] = [:]
  var seen = [UInt8](repeating: 0, count: dictionary.entries.count)
  var unknown = 0
  var total = 0.0
  for (index, token) in tokens.enumerated() {
    let (matches, frequency) = token.matches(pack.parts, eligible, &seen, UInt8(index + 1))
    if frequency == 0 { unknown += 1 }
    let idf = frequency == 0 ? 4 : inverseFrequency(pack.parts.documents, frequency)
    total += idf
    for (id, hit) in matches {
      candidates[id, default: Candidate(phrase: phrases[id] ?? 0)].add(hit, idf)
    }
  }
  let hasDigits = text.utf8.contains { (48...57).contains($0) }
  var list: [Ranked] = []
  for (id, candidate) in candidates {
    let entry = dictionary.entries[id]
    let group = pack.groups[entry.subgroup]
    if entry.subgroup == "alphanum" || group == "Flags" || group == "Component" { continue }
    let coverage = candidate.covers / total
    guard candidate.supported(dictionary, words.count, hasDigits, coverage, unknown) else {
      continue
    }
    let relevance = candidate.relevance(entry)
    guard relevance >= 4 else { continue }
    let hit = Hit(
      score: 0, kind: "bm25", match: candidate.terms.joined(separator: " + "), via: "related")
    guard var row = rank(id, hit) else { continue }
    row.terms = candidate.terms
    row.score = relevance
    row.coverage = coverage
    row.strong = candidate.named || candidate.terms.count >= 2
    row.exact = candidate.exact
    list.append(row)
  }
  list.sort(by: Ranked.precedes)
  guard let leader = list.first else { return [] }
  var distinct: [Ranked] = []
  for row in list {
    if row.score < leader.score * 0.75 || distinct.count == 2 { break }
    if !distinct.contains(where: { $0.family == row.family }) { distinct.append(row) }
  }
  return distinct
}

private func fusionWeight(_ top: Ranked, _ leader: Ranked, _ runnerUp: Ranked?) -> Double {
  if top.via != "related" || isEntryName(top.kind) || top.match == leader.match { return 0.3 }
  if top.match.components(separatedBy: " + ").count > leader.terms.count { return 0.3 }
  let clearLead = leader.score - (runnerUp?.score ?? 0) >= 0.7
  let confident = leader.terms.count >= 2 || leader.exact && leader.coverage >= 0.35
  return leader.strong && clearLead && confident ? 1.1 : 0.75
}

func fuse(_ original: [Ranked], _ extra: [Ranked]) -> [Ranked] {
  guard let top = original.first else { return extra }
  guard let leader = extra.first else { return original }
  if ["slang", "intent", "usage", "sense"].contains(top.kind), top.match.hasSpace {
    let phrase = top.match.spaceSeparatedWords
    if leader.terms.allSatisfy(phrase.contains) { return original }
  }
  let weight = fusionWeight(top, leader, extra.dropFirst().first)
  var merged: [Int: Ranked] = [:]
  for (index, var row) in original.enumerated() {
    row.score = 100 / Double(index + 1)
    merged[row.family] = row
  }
  for (index, var row) in extra.enumerated() {
    let points = 100 * weight / Double(index + 1)
    if merged[row.family] != nil {
      merged[row.family]?.score += points
    } else if row.strong || row.score >= 5.5 {
      row.score = points
      merged[row.family] = row
    }
  }
  if top.via == "related" && merged.count > 2 {
    merged = merged.filter { family, row in
      row.via != "related" || row.score >= 55 || row.match == top.match || isEntryName(row.kind)
        || extra.contains(where: { $0.family == family })
    }
  }
  return merged.values.sorted(by: Ranked.precedes)
}
