import assert from "node:assert/strict"
import test from "node:test"
import { readdirSync } from "node:fs"
import { searchLanguages } from "../src/multilingual.mjs"
import { catalog, languages, rows, split } from "../tools/entries.mjs"
import { normalized } from "../tools/family.mjs"
import { load, loadPack } from "../tools/load.mjs"

const [header, ...names] = rows("symbols/names.tsv")
const labels = header.slice(3)
const symbols = { scope: "symbols" }
const en = load("en")

test("each symbol has two localized alternatives and is discoverable in mixed and symbol-only search", () => {
  assert.deepEqual(labels, ["en", ...languages.filter(language => language !== "en"), "zh-Hant"])
  const vocabulary = readdirSync(new URL("../data/symbols/", import.meta.url))
    .filter(file => file.endsWith(".tsv") && file !== "names.tsv" && file !== "groups.tsv")
    .flatMap(file => rows("symbols/" + file).slice(1))
  const options = { ...symbols, limit: names.length, prefix: false, fuzzy: false }
  for (const [i, locale] of labels.entries()) {
    const dictionary = load(locale)
    const terms = new Map(names.map(([glyph]) => [glyph, new Set()]))
    const queries = new Map()
    for (const row of vocabulary) {
      const localized = split(row[3 + i])
      for (const glyph of row[0]) {
        for (const term of localized) terms.get(glyph).add(term)
      }
      for (const term of [...split(row[2]), ...localized]) {
        if (!queries.has(term)) queries.set(term, new Set())
        for (const glyph of row[0]) queries.get(term).add(glyph)
      }
    }
    const topSix = new Set()
    for (const [query, glyphs] of queries) {
      const hits = dictionary.search(query, options).map(hit => normalized(hit.emoji))
      for (const glyph of glyphs) {
        const rank = hits.indexOf(glyph)
        assert.ok(rank >= 0, [locale, query, glyph].join(" "))
        if (rank < 6 && dictionary.normalize(query) !== dictionary.normalize(dictionary.lookupSymbol(glyph).name)) {
          topSix.add(glyph)
        }
      }
    }
    const mixed = new Map()
    for (const [glyph, words] of terms) {
      const name = dictionary.normalize(dictionary.lookupSymbol(glyph).name)
      const alternatives = [...words].filter(word => dictionary.normalize(word) !== name)
      const distinct = new Set(alternatives.map(word => dictionary.normalize(word)).filter(Boolean))
      assert.ok(distinct.size >= 2, locale + " " + glyph)
      assert.ok(topSix.has(glyph), locale + " " + glyph)
      assert.ok(alternatives.some(query => {
        if (!mixed.has(query)) {
          const hits = dictionary.search(query, { limit: 60 }).filter(hit => hit.group === "Text Symbols")
          mixed.set(query, new Set(hits.map(hit => normalized(hit.emoji))))
        }
        return mixed.get(query).has(glyph)
      }), locale + " " + glyph)
    }
  }
})

test("every localized label, text presentation, literal and description resolves to its symbol", () => {
  assert.equal(names.length, 1101)
  assert.equal(new Set(names.map(([symbol]) => symbol)).size, names.length)
  assert.equal(en.textSymbols.filter(entry => entry.emoji.endsWith("\ufe0e")).length, 103)
  assert.deepEqual(new Set(en.textSymbols.map(entry => entry.subgroup)),
    new Set(["letterlike", "pictographs", "bullets-stars", "technical", "signs-standard"]))
  for (const [i, locale] of labels.entries()) {
    const dictionary = load(locale)
    const details = loadPack(locale, ".entries")
    assert.equal(dictionary.entries.length, catalog.length)
    assert.equal(dictionary.textSymbols.length, names.length)
    for (const [id, entry] of dictionary.textSymbols.entries()) {
      const [symbol, subgroup, , ...titles] = names[id]
      assert.equal(normalized(entry.emoji), symbol)
      assert.equal(entry.name, titles[i])
      assert.equal(entry.subgroup, subgroup)
      assert.deepEqual(dictionary.lookupSymbol(symbol), entry)
      assert.deepEqual(dictionary.lookup(entry.emoji), entry)
      assert.deepEqual(dictionary.variants(entry.emoji), [])
      assert.equal(dictionary.search(entry.name, symbols)[0]?.emoji, entry.emoji, locale + " " + entry.name)
      const results = dictionary.search(entry.name, { limit: 60 })
      assert.ok(results.some(hit => hit.emoji === entry.emoji), locale + " " + entry.name)
      assert.equal(dictionary.search(entry.emoji, symbols)[0]?.emoji, entry.emoji)
      const description = dictionary.describe(entry.emoji, details)
      assert.equal(description.terms.name[0], entry.name)
      assert.equal(description.group, "Text Symbols")
      assert.ok(["alias", "technical", "visual", "sense", "intent"].some(kind => description.terms[kind]?.length))
    }
  }
})

test("the localized section titles and their alternatives find all members of each group", () => {
  const [header, ...groups] = rows("symbols/groups.tsv")
  assert.deepEqual(header, ["subgroup", ...labels])
  assert.deepEqual(new Set(groups.map(row => row[0])), new Set(names.map(row => row[1])))
  for (const [i, locale] of labels.entries()) {
    const dictionary = load(locale)
    for (const [group, ...columns] of groups) {
      const members = dictionary.textSymbols.filter(entry => entry.subgroup === group)
      for (const query of split(columns[i])) {
        const hits = dictionary.search(query, { ...symbols, limit: names.length })
        const results = new Set(hits.map(hit => hit.emoji))
        assert.ok(members.every(member => results.has(member.emoji)), locale + " " + query)
      }
    }
  }
})

test("every language supports everyday vocabulary outside the formal character names", () => {
  for (const [locale, query, expected] of [
    ["ar", "علامة صح", "✓"], ["bn", "চেকবক্স", "☐"], ["cs", "fajfka", "✓"],
    ["de", "Umschalt", "⇧"], ["en", "bullet point", "•"], ["es", "casilla sin marcar", "☐"],
    ["fil", "karapatan ng may-akda", "©︎"], ["fr", "case à cocher", "☐"],
    ["hi", "सही का निशान", "✓"], ["id", "centang", "✓"], ["it", "spunta", "✓"],
    ["ja", "黒ポチ", "•"], ["ko", "빈 체크박스", "☐"], ["nl", "vinkje", "✓"],
    ["pl", "pole wyboru", "☐"], ["pt", "caixa de seleção", "☐"], ["ru", "галочка", "✓"],
    ["th", "ช่องทำเครื่องหมาย", "☐"], ["tr", "onay kutusu", "☐"], ["uk", "порожній чекбокс", "☐"],
    ["vi", "dấu tích", "✓"], ["zh-Hans", "复选框", "☐"], ["zh-Hant-HK", "核取方塊", "☐"]
  ]) {
    assert.ok(load(locale).search(query, symbols).some(hit => hit.emoji === expected), locale + " " + query)
  }
  const fallback = searchLanguages([en, load("fr")], "case à cocher", symbols)[0]
  assert.equal(fallback.matchedLocale, "fr")
  assert.equal(fallback.name, "ballot box")
  assert.equal(fallback.emoji, "☐")
})

test("exact symbol notation preserves case, punctuation, spelling and Unicode presentation", () => {
  for (const [query, value] of [
    ["cmd", "⌘"], ["U+2318", "⌘"], ["⌘", "⌘"], ["->", "→"], ["right arrow", "→"],
    ["alt", "⌥"], ["[x]", "☑︎"], ["[ ]", "☐"], ["mW", "㎽"], ["MW", "㎿"], ["pA", "㎀"],
    ["Pa", "㎩"], ["MB", "㎆"], ["mb", "㏔"], ["°C", "℃"], ["&copy;", "©︎"], ["c/o", "℅"],
    ["A♠️", "🂡"], ["a♠", "🂡"], ["white chess king", "♔"], ["©", "©︎"], ["Ω", "Ω"]
  ]) {
    assert.equal(en.search(query, symbols)[0]?.emoji, value, query)
  }
  assert.equal(en.search("comamnd", symbols)[0]?.via, "correction")
  assert.equal(en.search("comamnd", symbols)[0]?.emoji, "⌘")
  assert.deepEqual(en.search("comamnd", { ...symbols, fuzzy: false }), [])
  assert.ok(en.search("comman", symbols).some(hit => hit.emoji === "⌘" && hit.via === "prefix"))
  assert.deepEqual(en.search("comman", { ...symbols, prefix: false, fuzzy: false }), [])
  assert.equal(en.search("of interest", symbols)[0]?.emoji, "⌘")
  for (const [query, value] of [["esc", "⎋"], ["alt", "⌥"], ["mW", "㎽"], ["A♠️", "🂡"], ["[x]", "☑︎"]]) {
    assert.equal(en.search(query)[0]?.emoji, value, query)
  }
  assert.deepEqual(en.search("cmd", { limit: 0 }), [])
  assert.deepEqual(en.search("⌘", { scope: "invalid" }), [])
  assert.deepEqual(en.search(":heart:", symbols), [])
})

test("emoji keep their order and priority while explicit text, code points and symbol-only lookups stay available", () => {
  for (const [query, expected] of [
    ["coffee", "☕︎"], ["star", "☆"], ["check mark", "✓"], ["bullet point", "•"],
    ["heart", "❤︎"], ["♡", "♡"], ["✓", "✓"], ["☆", "☆"], ["information source", "ℹ︎"]
  ]) {
    const limit = 100
    const emoji = en.search(query, { limit, scope: "emoji" })
    const mixed = en.search(query, { limit })
    assert.ok(emoji.length > 0, query)
    assert.deepEqual(mixed.slice(0, emoji.length), emoji)
    assert.ok(mixed.slice(emoji.length).every(hit => hit.group === "Text Symbols"))
    assert.ok(mixed.some(hit => hit.emoji === expected), query)
    assert.equal(en.search(query, { limit: 1 })[0].emoji, emoji[0].emoji)
  }
  for (const entry of en.textSymbols) {
    assert.ok(en.search(entry.emoji).some(hit => hit.emoji === entry.emoji), entry.emoji)
  }
  for (const value of ["☕", "☕︎", "©︎", "©️", "❤︎", "❤️", "№", "℃", "⌘"]) {
    assert.deepEqual(en.search(value).map(hit => hit.emoji), [value])
  }
  assert.equal(en.search("U+2764 FE0E")[0].emoji, "❤︎")
  assert.equal(en.search("U+2764 FE0F")[0].emoji, "❤️")
  assert.equal(en.search("☕︎", { scope: "emoji" })[0].emoji, "☕")
})
