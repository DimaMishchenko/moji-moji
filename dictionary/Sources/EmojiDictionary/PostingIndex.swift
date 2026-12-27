struct PostingIndex: Sendable {
  let documents: Int
  let keys: [String]
  let offsets: [UInt32]
  let identifiers: [UInt16]
  let fields: [UInt8]
  let scores: [Int8]

  func index(of term: String) -> Int? {
    let i = lowerBound(keys, term)
    guard i < keys.count, keys[i].utf8.elementsEqual(term.utf8) else { return nil }
    return i
  }

  func contains(_ term: String) -> Bool {
    index(of: term) != nil
  }

  func range(of term: String) -> Range<Int>? {
    guard let row = index(of: term) else { return nil }
    return Int(offsets[row])..<Int(offsets[row + 1])
  }
}

func lowerBound(_ sorted: [String], _ target: String) -> Int {
  var lo = 0
  var hi = sorted.count
  while lo < hi {
    let mid = (lo + hi) / 2
    if sorted[mid].utf16.lexicographicallyPrecedes(target.utf16) {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  return lo
}
