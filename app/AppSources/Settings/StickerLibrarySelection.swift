struct StickerLibrarySelection {
  enum Movement { case select, extend, focus }

  private(set) var ids: Set<String> = []
  private(set) var focused: String?
  private var anchor: String?

  mutating func select(_ id: String, toggling: Bool = false) {
    if toggling {
      if !ids.insert(id).inserted { ids.remove(id) }
    } else {
      ids = [id]
    }
    focused = id
    anchor = id
  }

  mutating func selectAll(_ visible: [String]) {
    ids = Set(visible)
    if let focused, ids.contains(focused) { return }
    focused = visible.first
    anchor = focused
  }

  mutating func update(from previous: [String], to visible: [String], focusedInGrid: Bool) {
    ids.formIntersection(visible)
    if let focused, !visible.contains(focused) {
      let index = previous.firstIndex(of: focused) ?? 0
      self.focused =
        visible.first(where: ids.contains)
        ?? (index < visible.count ? visible[index] : visible.last)
    }
    if let anchor, !visible.contains(anchor) { self.anchor = nil }
    if focusedInGrid { enter(visible) }
  }

  mutating func enter(_ visible: [String]) {
    guard let first = visible.first else { return }
    if let focused, ids.contains(focused) { return }
    if let selected = visible.first(where: ids.contains) {
      focused = selected
      anchor = selected
    } else {
      select(focused.flatMap { visible.contains($0) ? $0 : nil } ?? first)
    }
  }

  mutating func move(by offset: Int, in visible: [String], movement: Movement) {
    guard let focused, let index = visible.firstIndex(of: focused) else {
      enter(visible)
      return
    }
    let next = min(max(index + offset, 0), visible.count - 1)
    switch movement {
    case .select:
      select(visible[next])
    case .focus:
      self.focused = visible[next]
      anchor = visible[next]
    case .extend:
      let start = anchor.flatMap { visible.firstIndex(of: $0) } ?? index
      anchor = visible[start]
      ids = Set(visible[min(start, next)...max(start, next)])
      self.focused = visible[next]
    }
  }
}
