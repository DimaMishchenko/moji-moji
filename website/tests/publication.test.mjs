import assert from "node:assert/strict"
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { test } from "node:test"
import { readDrafts, stageApproved } from "../scripts/drafts.mjs"
import { article, layout } from "../scripts/layout.mjs"
import { releasedPosts, slots } from "../scripts/publication.mjs"
import { feed, head } from "../scripts/search.mjs"
import { absolute, download, localize } from "../scripts/site.mjs"

const first = "2026-12-30"
const before = new Date("2026-12-30T08:16:59.999Z")
const after = new Date("2027-01-08T11:00:00Z")

function fixture(t) {
  const temp = mkdtempSync(join(tmpdir(), "moji-blog-"))
  t.after(() => rmSync(temp, { recursive: true, force: true }))
  const queue = join(temp, "drafts")
  const posts = join(temp, "posts")
  mkdirSync(queue)
  mkdirSync(posts)
  const days = slots(first, 3).map(slot => slot.slice(0, 10))
  const plan = ["one", "two", "three"].map((slug, i) => ({
    id: i + 1, publishOn: days[i], slug, description: "About " + slug, subject: "Topic " + slug,
    related: i === 0 ? ["two", "three"] : ["one"], copy: true
  }))
  writeFileSync(join(queue, "plan.json"), JSON.stringify(plan))
  for (const { slug } of plan) writeFileSync(join(queue, slug + ".md"), [
    "# Guide " + slug, "Try **this** in a note.", "Optional opening.", "## Copy a heart",
    "| Glyph | Name |\n| --- | --- |\n| ❤️ | Red heart |", "[Help](../../help/)",
    `[Download Moji Moji free](${download})`,
    "## Safety", "<script>alert(1)</script> [link](javascript:alert(2))"
  ].join("\n\n"))
  const languages = ["en", "es"]
  const spanish = join(queue, "translations", "es")
  mkdirSync(spanish, { recursive: true })
  const index = {}
  for (const { slug } of plan) {
    index[slug] = { subject: "Tema " + slug, description: "Información sobre " + slug }
    writeFileSync(join(spanish, slug + ".md"), readFileSync(join(queue, slug + ".md"), "utf8")
      .replace("# Guide", "# Guía").replace("Try **this** in a note.", "Prueba **esto** en una nota.")
      .replace("Optional opening.", "Introducción opcional.")
      .replace("Glyph | Name", "Emoji | Nombre").replace("Red heart", "Corazón rojo")
      .replace("[Help]", "[Ayuda]").replace("Download Moji Moji free", "Descarga Moji Moji gratis")
      .replace("[link]", "[enlace]")
      .replace("Copy a heart", "Copia un corazón").replace("Safety", "Seguridad"))
    for (const lang of languages) {
      mkdirSync(join(queue, "cards", lang), { recursive: true })
      writeFileSync(join(queue, "cards", lang, slug + ".jpg"), lang + " " + slug)
    }
  }
  writeFileSync(join(spanish, "index.json"), JSON.stringify(index))
  const stage = id => stageApproved(queue, posts, id, languages)
  const series = () => plan.map(entry => stage(entry.id))
  const read = now => releasedPosts(posts, languages, now)
  return { queue, posts, stage, read, series, spanish, languages }
}

test("weekly slots keep 09:17 in Prague over both clock changes and the new year", () => {
  assert.deepEqual(slots(first, 4), [
    "2026-12-30T08:17:00Z", "2027-01-04T08:17:00Z", "2027-01-06T08:17:00Z", "2027-01-11T08:17:00Z"
  ])
  assert.equal(slots(first, 12).at(-1), "2027-02-08T08:17:00Z")
  assert.deepEqual(slots("2027-03-24", 2), ["2027-03-24T08:17:00Z", "2027-03-29T07:17:00Z"])
  assert.deepEqual(slots("2027-10-27", 2), ["2027-10-27T07:17:00Z", "2027-11-01T08:17:00Z"])
  for (const invalid of ["2026-12-29", "2026-12-32", "2027-02-29", "2027-01-1", ""]) {
    assert.throws(() => slots(invalid, 1), /Monday/)
  }
})

test("review requires distinct numeric IDs and allows articles without related links", t => {
  const { queue } = fixture(t)
  const file = join(queue, "plan.json")
  const [first, second] = JSON.parse(readFileSync(file, "utf8"))
  delete first.related
  writeFileSync(file, JSON.stringify([first]))
  assert.deepEqual(readDrafts(queue)[0].related, [])
  for (const id of [1, 0, "2", 1.5]) {
    writeFileSync(file, JSON.stringify([first, { ...second, id }]))
    assert.throws(() => readDrafts(queue), /IDs/)
  }
})

test("one complete guide is prepared at a time without unrelated sources or overwrites", t => {
  const { queue, posts, stage, read } = fixture(t)
  writeFileSync(join(queue, "one.csv"), "Private notes")
  for (const id of [[], [1, 2], 0, 4]) assert.throws(() => stage(id), /approved draft ID/)
  assert.deepEqual(readdirSync(posts), [])
  assert.equal(stage(1), "2026-12-30T08:17:00Z")
  assert.deepEqual(readdirSync(join(posts, "one")).sort(), ["en.json", "es.json", "media", "post.json"])
  assert.deepEqual(read(after).map(post => post.slug), ["one"])
  const file = join(queue, "plan.json")
  const plan = JSON.parse(readFileSync(file, "utf8"))
  plan[2].publishOn = first
  writeFileSync(file, JSON.stringify(plan))
  assert.throws(() => stage(3), /slot in use/)
  assert.throws(() => stage(1), /already exists/)
  assert.deepEqual(readdirSync(posts), ["one"])
})

test("missing or incomplete translations, media or cards leave the public folder untouched", t => {
  const { queue, posts, spanish, stage } = fixture(t)
  const file = join(spanish, "one.md")
  const body = readFileSync(file, "utf8")
  for (const broken of [
    body.replace("Prueba **esto** en una nota.", "Try **this** in a note."),
    body.replace("Copia un corazón", "Copy a heart"),
    body.replace("Copia un corazón", "Copy a heart  "),
    body.split("## Seguridad")[0],
    body.replace("Introducción opcional.", ""),
    body.replace("Introducción opcional.", "Optional opening."),
    body.replace("[Ayuda](../../help/)", "[Help](../../help/)"),
    body.replace("[Ayuda](../../help/)", "Ayuda"),
    body.replace(download, "https://example.org/"),
    body.replace("Corazón rojo", "Red heart").replace("Emoji | Nombre", "Glyph | Name"),
    body.replace("[Ayuda](../../help/)", "![Example](examples/other.webp \"Test\")")
  ]) {
    writeFileSync(file, broken)
    assert.throws(() => stage(1), /Check /)
    assert.deepEqual(readdirSync(posts), [])
  }
  rmSync(file)
  assert.throws(() => stage(1), /one.md/)
  writeFileSync(file, body)
  rmSync(join(queue, "cards", "es", "one.jpg"))
  assert.throws(() => stage(1), /one.jpg/)
  assert.deepEqual(readdirSync(posts), [])
  assert.ok(!readdirSync(queue).some(path => path.startsWith(".release-")))
})

test("a guide brings just its own examples and sharing image into the publication queue", t => {
  const { queue, posts, read, stage, spanish } = fixture(t)
  mkdirSync(join(queue, "examples"))
  mkdirSync(join(queue, "covers"))
  for (const name of ["one", "two", "spare"]) {
    writeFileSync(join(queue, "examples", name + ".webp"), name)
    writeFileSync(join(queue, "covers", name + ".webp"), name + " illustration")
  }
  writeFileSync(join(queue, "examples", "one.mp4"), "clip")
  const showcase = '[![A & B](examples/one.webp "First")](examples/one.mp4)\n![A < B](examples/two.webp "Second")'
  for (const directory of [queue, spanish]) {
    const file = join(directory, "one.md")
    const body = readFileSync(file, "utf8").replace("## ", showcase + "\n\n## ") +
      '\n\n![A single view](examples/one.webp "First")'
    writeFileSync(file, directory === spanish
      ? body.replace("A & B", "A y B").replace("A < B", "A menor que B").replace("A single view", "Una vista")
      : body)
  }
  mkdirSync(join(spanish, "examples"))
  writeFileSync(join(spanish, "examples", "one.mp4"), "clip en español")
  assert.throws(() => stageApproved(queue, posts, 1, ["en", "es", "fr"]), /one.mp4/)
  assert.deepEqual(readdirSync(posts), [])
  const date = stage(1)
  assert.deepEqual(read(before), [])
  const released = read(new Date(date))
  assert.equal(released.length, 1)
  const folder = join(posts, "one")
  assert.deepEqual(readdirSync(join(folder, "examples")).sort(), ["one.webp", "two.webp"])
  assert.equal(readFileSync(join(folder, "media", "es", "examples", "one.mp4"), "utf8"), "clip en español")
  assert.equal(readFileSync(join(folder, "media", "en", "examples", "one.mp4"), "utf8"), "clip")
  assert.equal(readFileSync(join(folder, "media", "es", "share.jpg"), "utf8"), "es one")
  assert.equal(readFileSync(join(folder, "cover.webp"), "utf8"), "one illustration")
  assert.equal(released[0].illustration, true)
  const post = { ...JSON.parse(readFileSync(join(folder, "en.json"))), ...released[0], formattedDate: date }
  const page = { ...localize("en"), articles: [post], post, path: post.path, hub: "../../", translations: ["en"] }
  const html = article(page)
  assert.match(article({ ...page, post: { ...post, showcase: undefined } }), /src="..\/..\/blog\/one\/cover.webp"/)
  assert.doesNotMatch(html, /cover\.webp/)
  assert.equal(html.match(/<figure class="guide-examples"/g).length, 2)
  assert.equal(html.match(/type="radio"/g).length, 2)
  assert.match(html, /href="examples\/one.mp4"/)
  assert.match(html, /src="examples\/one.webp" alt="A &amp; B" fetchpriority="high"/)
  assert.match(html, /src="examples\/two.webp" alt="A &lt; B" fetchpriority="low"/)
  assert.match(head(page), /blog\/one\/share.jpg/)
  const graph = JSON.parse(head(page).match(/<script type="application\/ld\+json">(.+)<\/script>/)[1])["@graph"]
  const story = graph.find(item => item["@type"] === "WebPage").mainEntity
  assert.equal(story.mentions["@id"], absolute("#app"))
  assert.deepEqual(story.video, [{
    "@type": "VideoObject", name: "Guide one · First", description: "A & B",
    thumbnailUrl: absolute("blog/one/examples/one.webp"), uploadDate: date,
    contentUrl: absolute("blog/one/examples/one.mp4"), inLanguage: "en"
  }])
  assert.ok(html.indexOf('class="summary"') < html.indexOf('class="guide-examples"'))
  assert.doesNotMatch(html, /examples\/spare\.webp|\bundefined\b|!\[/)
})

test("in-text links become navigable only when the target is public", t => {
  const { queue, posts, read, series, spanish } = fixture(t)
  const file = join(queue, "one.md")
  const original = readFileSync(file, "utf8")
  for (const slug of ["missing", "one"]) {
    writeFileSync(file, original + "\n\n[See another guide](" + slug + ".md)")
    assert.throws(() => readDrafts(queue), /Check guide link/)
  }
  writeFileSync(file, original.replace("Optional opening.", "Read [the other guide](two.md).") +
    "\n\nTry [the last one](three.md).")
  const spanishFile = join(spanish, "one.md")
  writeFileSync(spanishFile, readFileSync(spanishFile, "utf8").replace("Introducción opcional.", "Lee [la otra guía](two.md).") +
    "\n\nLee [la última](three.md).")
  const dates = series()
  assert.doesNotMatch(readFileSync(join(posts, "one", "en.json"), "utf8"), /two\.md|three\.md/)
  function render(now) {
    const articles = read(now).map(post => ({
      ...JSON.parse(readFileSync(join(posts, post.slug, "en.json"), "utf8")), ...post, formattedDate: post.date
    }))
    const post = articles.find(item => item.slug === "one")
    return article({ ...localize("en"), articles, post, hub: "../../", root: "../../" })
  }
  const firstOnly = render(new Date(dates[0]))
  assert.match(firstOnly, /Read the other guide\./)
  assert.match(firstOnly, /Try the last one\./)
  assert.doesNotMatch(firstOnly, /\.md|blog\/two\/|blog\/three\//)
  const second = render(new Date(dates[1]))
  assert.ok(second.includes('<a href="../../blog/two/">the other guide</a>'))
  assert.doesNotMatch(second, /\.md|blog\/three\//)
  assert.ok(render(after).includes('<a href="../../blog/three/">the last one</a>'))
})

test("local example paths, descriptions, labels and files are checked before staging", t => {
  const { queue, posts, stage } = fixture(t)
  const file = join(queue, "two.md")
  const draft = readFileSync(file, "utf8")
  for (const block of [
    '![Photo](https://example.org/a.webp "First")', '![Photo](examples/../private.webp "First")',
    '![](examples/a.webp "First")', '![Photo](examples/a.webp "")',
    '[![Photo](examples/a.webp "First")](../private.mp4)',
    '![Photo](examples/a.webp "First")\n![Other](examples/b.webp "First")'
  ]) {
    writeFileSync(file, draft + "\n\n" + block)
    assert.throws(() => readDrafts(queue), /example/)
  }
  writeFileSync(file, draft + '\n\n![Photo](examples/missing.webp "First")')
  assert.throws(() => stage(2), /missing.webp/)
  assert.deepEqual(readdirSync(posts), [])
})

test("each article appears in every language together at its release time", t => {
  const { posts, series, read } = fixture(t)
  const dates = series()
  assert.deepEqual(read(before), [])
  const justReleased = read(new Date(dates[0]))
  assert.deepEqual(justReleased.map(post => post.slug), ["one"])
  assert.deepEqual(justReleased[0].translations, ["en", "es"])
  assert.deepEqual(justReleased[0].editions.es.sections.map(s => s.id), ["copy-a-heart", "safety"])
  assert.equal(justReleased[0].editions.es.sections[0].heading, "Copia un corazón")
  assert.deepEqual(read(new Date(dates[1]))[0].translations, ["en", "es"])
  const all = read(after)
  assert.deepEqual(all.map(post => post.slug), ["three", "two", "one"])
  assert.deepEqual(read(after), all)
  const file = join(posts, "one", "post.json")
  const metadata = JSON.parse(readFileSync(file, "utf8"))
  for (const approved of [false, undefined, "true"]) {
    writeFileSync(file, JSON.stringify({ ...metadata, approved }))
    assert.deepEqual(read(after).map(post => post.slug), ["three", "two"])
  }
  writeFileSync(file, JSON.stringify({ ...metadata, publishAt: "2027-02-29T09:00:00Z" }))
  assert.throws(() => read(after), /Invalid publication/)
  assert.throws(() => read(new Date("invalid")), /cutoff/)
  writeFileSync(file, JSON.stringify(metadata))
  writeFileSync(join(posts, "one", "es.json"), "{}")
  assert.throws(() => read(after), /Check title for one in es/)
  rmSync(join(posts, "one", "es.json"))
  assert.throws(() => read(after), /es.json/)
  rmSync(join(posts, "one", "en.json"))
  assert.throws(() => read(after), /en.json/)
})

test("related links and feed entries stay hidden until due, and guide text cannot inject HTML", t => {
  const { posts, series, read } = fixture(t)
  const dates = series()
  const base = localize("en")
  function render(now) {
    const articles = read(now).map(post => ({
      ...JSON.parse(readFileSync(join(posts, post.slug, "en.json"), "utf8")), ...post, formattedDate: post.date
    }))
    const post = articles.find(post => post.slug === "one")
    const page = { ...base, articles, post, path: post.path, hub: "../../", root: "../../", translations: post.translations }
    return { html: layout(page, "", article(page)), atom: feed(page) }
  }
  const firstPage = render(new Date(dates[0]))
  assert.doesNotMatch(firstPage.html + firstPage.atom, /blog\/(two|three)\//)
  assert.match(firstPage.html, /<strong>this<\/strong>/)
  assert.equal(firstPage.html.match(/class="download"/g).length, 1)
  assert.doesNotMatch(firstPage.html, /id="requirements"|class="closing-actions"|Apple silicon|No account needed/)
  assert.match(firstPage.html, /class="foot"/)
  assert.match(firstPage.html, /<th scope="row">❤️<\/th>/)
  assert.ok(firstPage.html.includes(`<a href="${download}" class="download"><svg`))
  assert.match(firstPage.html, /Download Moji Moji free<\/a><\/p>/)
  assert.match(firstPage.html, /href="..\/..\/help\/"/)
  assert.doesNotMatch(firstPage.html, /<script>|href="javascript:/)
  const latest = render(after)
  assert.match(latest.html, /blog\/two\//)
  assert.match(latest.atom, /blog\/three\//)
  assert.ok(latest.atom.includes("<published>" + dates[2] + "</published>"))
  assert.equal((latest.atom.match(/<entry>/g) ?? []).length, 3)
})
