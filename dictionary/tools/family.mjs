export const normalized = glyph => glyph.replace(/[\ufe0e\ufe0f]/g, "")

const equivalent = new Map([
  ["👭", "🧑‍🤝‍🧑"], ["👫", "🧑‍🤝‍🧑"], ["👬", "🧑‍🤝‍🧑"],
  ["🧑‍❤‍💋‍🧑", "💏"], ["🧑‍❤‍🧑", "💑"],
  ["👴", "🧓"], ["👵", "🧓"], ["🤴", "🫅"], ["👸", "🫅"],
  ["🎅", "🧑‍🎄"], ["🤶", "🧑‍🎄"], ["🤰", "🫄"], ["🫃", "🫄"], ["🕺", "💃"]
])

export function family(base) {
  const key = normalized(base).replace(/‍[♀♂]|‍➡/gu, "").replace(/[👨👩]/gu, "🧑").replace(/[👦👧]/gu, "🧒")
  return equivalent.get(key) ?? key
}

export function profiles(catalog) {
  const values = new Map()
  for (const [id, [glyph, base, , subgroup]] of catalog.entries()) {
    if (glyph !== base || !subgroup.startsWith("person")) continue
    const index = (glyph.includes("‍➡") ? 3 : 0)
      + (/[♂👦👨👴🤴🎅🫃🕺]/u.test(glyph) ? 1 : /[♀👧👩👵👸🤶🤰💃]/u.test(glyph) ? 2 : 0)
    const group = family(glyph)
    if (!values.has(group)) values.set(group, [])
    const ids = values.get(group)
    if (ids[index] !== undefined) throw new Error("Ambiguous role family " + glyph)
    ids[index] = id
  }
  return [...values.values()].filter(ids => ids.filter(Number.isInteger).length > 1)
}
