import assert from "node:assert/strict"
import test from "node:test"
import { exactInput, hanForm, notation, spelling } from "../src/language.mjs"
import { glyphs, languages, locales, readEntries, rows } from "../tools/entries.mjs"
import { load, loadPack } from "../tools/load.mjs"

test("each locale has its own entries and every authored term reaches its intended emoji", () => {
  const fullNotes = new Set([...languages, "es-MX", "fr-CA", "pt-PT", "zh-Hant", "zh-Hant-HK"])
  const profiles = []
  for (const locale of locales) {
    const index = load(locale)
    const { pack } = index
    const regional = index.locale !== locale
    assert.equal(index.region, locale)
    if (!regional) profiles.push(locale, ...Object.keys(pack.regional))
    const data = loadPack(locale, ".entries")
    const local = data.regionalTerms[locale]
    const covered = new Set()
    const notes = readEntries(locale, (emoji, kind, term, source) => {
      const id = glyphs.get(emoji)
      const key = notation(term) || index.normalize(term) || term
      const direct = exactInput(term, hanForm(spelling(term), pack.han))
      if (direct && Object.hasOwn(pack.explicit, direct) && pack.explicit[direct].includes(id)) return
      const fields = data.details[emoji]
      if (!fields[kind]?.includes(term) || (regional && !local[emoji]?.includes(term))) {
        assert.fail("Missing " + [locale, emoji, kind, term].join(" "))
      }
      if (source) assert.ok(data.sources[emoji][term].includes(source))
      if (!covered.has(emoji)) {
        const standard = [fields.name, fields.keyword, fields.regionName, fields.regionKeyword].flat()
        if (!standard.some(title => index.normalize(title) === key)) covered.add(emoji)
      }
      const token = notation(term) ?? term
      if (!index.exact(key).some(([candidate]) => candidate === id)
          && !(Object.hasOwn(pack.notation, token) && pack.notation[token].includes(id))
          && ![pack.emoticons, pack.symbols, pack.codes, pack.keycaps].some(table => table[term] === id)) {
        assert.fail("Unindexed " + [locale, emoji, kind, term].join(" "))
      }
    })
    assert.deepEqual({ ...notes }, regional ? data.regionalNotes[locale] ?? {} : data.notes)
    const texts = Object.values(notes).map(note => note.text)
    for (const text of texts) assert.doesNotMatch(text, /\u2014/, locale)
    assert.equal(new Set(texts).size, texts.length, locale)
    if (fullNotes.has(locale)) assert.equal(texts.length, Object.keys(data.details).length, locale)
    assert.ok(covered.size, locale)
    if (regional) continue
    for (const [id, entry] of index.entries.entries()) {
      if (entry.base === id && !entry.subgroup.endsWith("-flag") && pack.groups[entry.subgroup] !== "Component") {
        assert.ok(covered.has(entry.emoji), "No original term for " + locale + " " + entry.emoji)
      }
    }
  }
  assert.deepEqual(profiles.sort(), locales)
})

test("terminology references have distinct HTTPS sources", () => {
  const [header, ...references] = rows("references.tsv")
  assert.deepEqual(header, ["language", "subject", "reference"])
  const seen = new Set()
  for (const [locale, subject, url, ...extra] of references) {
    assert.ok(locale && subject && !extra.length)
    assert.equal(new URL(url).protocol, "https:")
    assert.ok(!seen.has(url), url)
    seen.add(url)
  }
})
