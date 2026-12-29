import test from "node:test"
import assert from "node:assert/strict"
import { catalog, languages, release } from "../tools/entries.mjs"
import { load, loadPack } from "../tools/load.mjs"

test("the supported repertoire is complete and unambiguous", () => {
  assert.deepEqual(languages, "ar bn cs de en es fil fr hi id it ja ko nl pl pt ru th tr uk vi zh".split(" "))
  assert.equal(catalog.length, release.entries)
  assert.equal(new Set(catalog.map(([emoji]) => emoji.replaceAll("\ufe0f", ""))).size, catalog.length)
  assert.equal(catalog.filter(([emoji, base]) => emoji === base).length, release.bases)
  assert.equal(catalog.filter(row => row[2] === "Component").length, 9)
  assert.equal(catalog.filter(row => row[3].endsWith("-flag")).length, 262)
})

for (const locale of languages) {
  test(locale + " retrieves every glyph, localized name, variant, and qualified shortcode", () => {
    const dictionary = load(locale)
    const details = loadPack(locale, ".entries").details
    assert.equal(dictionary.locale, locale)
    assert.equal(dictionary.unicode, release.emoji)
    assert.equal(dictionary.entries.length, catalog.length)
    assert.equal(Object.keys(details).length, release.bases)
    for (const [i, [emoji, base, group, subgroup, version]] of catalog.entries()) {
      const entry = dictionary.entries[i]
      const info = dictionary.lookup(emoji)
      assert.deepEqual(info, { emoji, name: entry.name, base, group, subgroup, version })
      assert.ok(entry.name.trim())
      assert.equal(dictionary.search(emoji.replaceAll("\ufe0f", ""))[0]?.emoji, emoji)
      assert.equal(dictionary.search(entry.name)[0]?.emoji, emoji, entry.name)
      assert.ok(dictionary.variants(base).some(v => v.emoji === emoji), emoji)
      assert.ok(Object.hasOwn(details, base))
    }
    for (const titles of Object.values(dictionary.pack.titles)) {
      for (const [id, name] of titles) {
        if (dictionary.entries[id].base === id) continue
        assert.ok(dictionary.search(name).some(hit => hit.emoji === dictionary.entries[id].emoji), name)
      }
    }
    assert.ok(Object.keys(dictionary.pack.codes).length >= 1913)
    for (const field of ["codes", "emoticons", "symbols", "keycaps"]) {
      for (const [code, id] of Object.entries(dictionary.pack[field])) {
        assert.equal(dictionary.search(code)[0]?.emoji, dictionary.entries[id].emoji, code)
        if (field === "codes") {
          const open = code.slice(0, -1)
          const target = dictionary.entries[id].emoji
          const hits = dictionary.search(open)
          assert.ok(hits.some(hit => hit.emoji === target), open)
          if (!Object.hasOwn(dictionary.pack.emoticons, open)) assert.equal(hits[0].emoji, target, open)
        }
      }
    }
    assert.equal(dictionary.search(dictionary.lookup("🏽").name + " " + dictionary.lookup("👍").name)[0]?.emoji, "👍🏽")
  })
}
