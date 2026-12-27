import Foundation

private let hiragana = regex(#"^\p{sc=Hiragana}+$"#)

private struct VisualEvidence {
  var weight: Double = 0
  var terms: [String] = []
  var core = 0
}

private func longestLabel(
  _ units: [UInt16], _ written: [UInt16]?, _ start: Int, _ compact: Bool,
  _ labels: [String: String], _ maximum: Int
) -> (term: String, label: String, end: Int)? {
  let limit = min(start + maximum, units.count)
  for end in stride(from: limit, to: start, by: -1) {
    if !compact && end != units.count && units[end] != 32 { continue }
    let term = String(decoding: units[start..<end], as: UTF16.self)
    if let written, let label = labels[String(decoding: written[start..<end], as: UTF16.self)] {
      return (term, label, end)
    }
    if let label = labels[term] { return (term, label, end) }
  }
  return nil
}

extension SearchIndex {
  func embeddedPhrases(_ scores: inout Scores, _ text: String) {
    guard text.utf16.count <= 64,
      !pack.negators.contains(where: { text.range(of: $0, options: .literal) != nil })
    else { return }
    let compact = text.utf16.filter { $0 != 32 }
    guard (3...40).contains(compact.count) else { return }
    var candidates: [(id: Int, kind: String, part: String, weight: Double)] = []
    var strongest: Double = 0
    for start in 0..<(compact.count - 1) {
      let maximum = min(16, compact.count - start, compact.count - 1)
      let minimum = max(2, (compact.count + 3) / 4)
      for size in stride(from: maximum, through: minimum, by: -1) {
        let part = String(decoding: compact[start..<(start + size)], as: UTF16.self)
        guard !context.contains(part), !descriptors.contains(part),
          visualWords[part].map(visualModifiers.contains) != true,
          size != 2 || !hiragana.matches(part), locale != "th" || size >= 4
        else { continue }
        let hits = exact(part)
          .filter {
            isEntryName($0.kind)
              || ["intent", "technical", "slang", "sense", "visual", "usage"].contains($0.kind)
          }
        let coverage = Double(size) / Double(compact.count)
        guard (1...14).contains(hits.count), coverage >= 0.32 || hits.count <= 4 else { continue }
        let specificity = 17 * coverage + 12 / sqrt(Double(hits.count))
        for (id, kind, extra) in hits {
          let relevance = (points[kind, default: 0] + extra - 110) / 3
          let weight = Double(7 * min(6, size)) + specificity + min(9, relevance)
          strongest = max(strongest, weight)
          candidates.append((id, kind, part, weight))
        }
        break
      }
    }
    for (id, kind, part, weight) in candidates where weight >= strongest - 9 {
      best(&scores, id, min(124, 69 + weight * 0.8), kind, part, "related")
    }
  }

  private func visualEvidence(_ clues: [String: String], _ order: [String]) -> [Int: VisualEvidence]
  {
    var hits: [Int: VisualEvidence] = [:]
    for feature in order {
      guard let term = clues[feature], let levels = pack.appearance.members[feature],
        let primary = levels.first
      else { continue }
      let modifier = visualModifiers.contains(feature)
      let specificity = 3 / sqrt(Double(max(1, primary.count)))
      for (level, ids) in levels.enumerated() {
        let weight = (level == 0 ? 5 : 2) + specificity
        for id in ids {
          var hit = hits[id] ?? VisualEvidence()
          hit.terms.append(term)
          hit.weight += weight
          if level == 0 && !modifier { hit.core += 1 }
          hits[id] = hit
        }
      }
    }
    return hits
  }

  func matchAppearance(_ scores: inout Scores, _ text: String, _ surfaceOf: Surface) {
    let compact = continuous(text)
    guard text.utf16.count <= 128, text.hasSpace || compact else { return }
    let exact = scores.values.filter { $0.match == text && $0.via == nil }
    guard exact.allSatisfy({ ["visual", "namePart", "shortened", "condensed"].contains($0.kind) })
    else { return }
    if compact {
      if pack.negators.contains(where: { text.range(of: $0, options: .literal) != nil }) { return }
    } else if text.spaceSeparatedWords.contains(where: pack.negators.contains) {
      return
    }
    let units = Array(text.utf16)
    let input = surfaceOf(text)
    let written = input != text && input.utf16.count == units.count ? Array(input.utf16) : nil
    var clues: [String: String] = [:]
    var order: [String] = []
    var covered = 0
    var content = 0
    var start = 0
    while start < units.count {
      if units[start] == 32 {
        start += 1
        continue
      }
      if let (term, feature, end) = longestLabel(
        units, written, start, compact, visualWords, longestFeature)
      {
        if clues.updateValue(term, forKey: feature) == nil { order.append(feature) }
        covered += end - start
        start = end
      } else {
        let end = compact ? start + 1 : (units[start...].firstIndex(of: 32) ?? units.count)
        let token = String(decoding: units[start..<end], as: UTF16.self)
        if !context.contains(token) { content += end - start }
        start = end
      }
    }
    guard (2...9).contains(clues.count), Double(covered) * (compact ? 3 : 1.4) >= Double(content),
      exact.isEmpty || clues.count >= 3
    else { return }
    if content > 0, clues.count == 2,
      scores.values.contains(where: {
        $0.kind == "name" && $0.via == "correction"
      })
    {
      return
    }
    var candidates: [(id: Int, hit: VisualEvidence, value: Double)] = []
    for (id, hit) in visualEvidence(clues, order) {
      let count = hit.terms.count
      guard hit.core > 0, count >= 2, Double(count) >= Double(clues.count) * 0.72 else { continue }
      let prior = scores[id]
      let support = prior?.via == nil ? min(10, (prior?.score ?? 0) / 13) : 0
      let value = Double(14 * count) + hit.weight + support
      candidates.append((id, hit, value))
    }
    guard let top = candidates.map(\.value).max() else { return }
    let strongest = candidates.filter { $0.value >= top - 3 }
    guard strongest.count <= 8 else { return }
    let supported = strongest.contains { scores[$0.id] != nil }
    let specific = scores.values.contains { $0.via == nil && $0.score >= 92 }
    if clues.count == 2 && content > 0 {
      if specific && !compact && !supported && clues["face"] == nil && clues["eye"] == nil {
        return
      }
      if scores.values.contains(where: {
        $0.kind == "combined" && $0.score >= 104
          && $0.match.components(separatedBy: " + ").count >= 3
      }) {
        return
      }
    }
    let incidental =
      !compact && !scores.isEmpty && !supported && clues.count == 2 && covered < content * 2
    for (id, hit, value) in strongest {
      let partial = hit.terms.count < 3 || hit.terms.count < clues.count
      let incomplete = content > 0 && !compact && specific && !supported && partial
      let base = incidental && hit.core < 2 ? 84 : (incomplete ? 121 : 146)
      let score = Double(base + min(28, (hit.terms.count - 2) * 10)) + 2.5 * (value - top)
      best(&scores, id, score, "appearance", hit.terms.joined(separator: " + "))
    }
  }

  func discover(_ scores: inout Scores, _ text: String) {
    guard !text.spaceSeparatedWords.contains(where: pack.negators.contains) else { return }
    let compact = continuous(text)
    let compounds = locale == "de" || locale == "nl"
    let units = Array(text.utf16)
    var topics: [String] = []
    var general = false
    var start = 0
    while start < units.count {
      if units[start] == 32 {
        start += 1
        continue
      }
      if let (_, tag, end) = longestLabel(units, nil, start, compact, topicWords, longestTopic) {
        if tag == "general" { general = true } else if tag != "link" { topics.append(tag) }
        start = end
      } else {
        guard compounds else { return }
        let end = units[start...].firstIndex(of: 32) ?? units.count
        guard let compound = compoundTopics(Array(units[start..<end])) else { return }
        topics.append(contentsOf: compound)
        start = end
      }
    }
    topics = unique(topics)
    guard let head = topics.first, topics.count <= 4 else { return }
    let scoped = topics.count > 1 || general
    if !scoped && (scores.count >= 6 || pigments.contains(head) || head == "fly") { return }
    let sets = topics.map { pack.topics.members[$0] ?? [] }.sorted { $0.count < $1.count }
    guard let smallest = sets.first, !smallest.isEmpty else { return }
    let others = sets.dropFirst().map(Set.init)
    var matches = smallest.filter { id in others.allSatisfy { $0.contains(id) } }
    guard !matches.isEmpty else { return }
    let full = scores.values.contains { $0.match == text && $0.via == nil && $0.kind != "combined" }
    if scoped && !full {
      let ids = Set(matches)
      scores = scores.filter { ids.contains($0.key) || $0.value.match == text }
    }
    let multipleGroups = Set(matches.map { entries[$0].subgroup }).count > 1
    if multipleGroups {
      func relevance(_ id: Int) -> Double { (scores[id]?.score ?? 0) + entries[id].common }
      matches.sort { relevance($0) > relevance($1) }
    }
    var repeats: [String: Int] = [:]
    for id in matches {
      let key = entries[id].subgroup
      let count = repeats[key, default: 0]
      repeats[key] = count + 1
      let penalty = multipleGroups ? min(count, 4) * 4 : 0
      let score = (scoped && !full ? 136 : 110) - penalty
      best(&scores, id, Double(score), "category", text, "related")
    }
  }

  private func compoundTopics(_ units: [UInt16]) -> [String]? {
    guard units.count >= 6 else { return nil }
    for split in 3...(units.count - 3) {
      let first = String(decoding: units[..<split], as: UTF16.self)
      guard let left = topicWords[first], pack.topics.members[left] != nil else { continue }
      for suffix in ["", "s", "en"] where units[split...].starts(with: suffix.utf16) {
        let second = String(decoding: units[(split + suffix.utf16.count)...], as: UTF16.self)
        if let right = topicWords[second], pack.topics.members[right] != nil {
          return [left, right]
        }
      }
    }
    return nil
  }
}
