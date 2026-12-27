import assert from "node:assert/strict"
import test from "node:test"
import { normalized } from "../tools/family.mjs"
import { load } from "../tools/load.mjs"
import { locales } from "../tools/entries.mjs"
import { queries } from "./queries.mjs"

test("search maintains preferred first choices, accepted first choices and top-six recall by query type", () => {
  const minimum = {
    ordinary: { count: 367, preferred: 358, first: 363, topSix: 366 },
    regional: { count: 100, preferred: 97, first: 98, topSix: 100 },
    variant: { count: 101, preferred: 91, first: 92, topSix: 94 },
    plural: { count: 117, preferred: 104, first: 106, topSix: 115 },
    inflected: { count: 90, preferred: 66, first: 67, topSix: 72 },
    reaction: { count: 92, preferred: 46, first: 62, topSix: 87 },
    ambiguous: { count: 88, preferred: 39, first: 53, topSix: 72 },
    slang: { count: 44, preferred: 19, first: 26, topSix: 33 },
    typo: { count: 44, preferred: 36, first: 37, topSix: 40 }
  }
  const scores = new Map(Object.keys(minimum).map(kind => [kind, { count: 0, preferred: 0, first: 0, topSix: 0 }]))
  const seen = new Set()
  let negatives = 0, empty = 0
  for (const locale of locales) {
    const index = load(locale)
    const cases = queries.filter(row => row.locale === locale)
    assert.ok(cases.length, locale)
    for (const { query, kind, preferred, also } of cases) {
      seen.add(locale + "\t" + query)
      const hits = index.search(query).slice(0, 6).map(hit => normalized(hit.emoji))
      if (kind === "negative") {
        assert.equal(preferred.length + also.length, 0)
        negatives++
        if (!hits.length) empty++
        continue
      }
      const score = scores.get(kind)
      const best = preferred.map(normalized)
      const accepted = best.concat(also.map(normalized))
      assert.ok(best.length && accepted.every(glyph => index.lookup(glyph)), locale + " " + query)
      score.count++
      if (best.includes(hits[0])) score.preferred++
      if (accepted.includes(hits[0])) score.first++
      if (hits.some(hit => accepted.includes(hit))) score.topSix++
    }
  }
  assert.equal(seen.size, queries.length)
  assert.equal(negatives, 122)
  assert.ok(empty >= 107, "Correctly empty results " + empty)
  for (const [kind, score] of scores) {
    const target = minimum[kind]
    assert.equal(score.count, target.count, kind)
    for (const metric of ["preferred", "first", "topSix"]) {
      assert.ok(score[metric] >= target[metric], [kind, metric, score[metric], "below", target[metric]].join(" "))
    }
  }
})
