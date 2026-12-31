import { test } from "node:test"
import assert from "node:assert/strict"
import { existsSync, readFileSync, readdirSync, statSync } from "node:fs"
import { load, loadKaomojiPack } from "../../dictionary/tools/load.mjs"
import { absolute, base, download, folder, hreflang, introduction, locales, localize, repo } from "../scripts/site.mjs"
import { documents } from "../scripts/documents.mjs"
import { build, engines, visit } from "./browser.mjs"

const files = readdirSync(build, { recursive: true })
const read = file => readFileSync(new URL(file, build), "utf8")
const markdown = { help: "Help.md", privacy: "PrivacyPolicy.md", terms: "TermsOfUse.md" }

test("the launch article includes a real local example and the measured comparisons in every language", () => {
  for (const lang of locales) {
    const { articles, sample, strings, searches, inputExamples } = localize(lang)
    const post = articles.find(item => item.path === introduction)
    assert.ok(post.opening.includes(strings.phrase) && post.opening.includes(sample[0]), lang)
    assert.ok(post.opening.includes("Moji Moji") && post.opening.includes("Mac"), lang)
    assert.deepEqual(post.sections.map(section => section.id), ["shortcut", "comparison", "features", "ai"])
    const [shortcut, comparison, features, ai] = post.sections.map(section => section.paragraphs.join(" "))
    for (const [paragraph, row] of [[shortcut, searches[1]], [comparison, searches[2]]]) {
      assert.ok(paragraph.includes(row.query) && paragraph.includes(row.moji[0]), lang)
    }
    for (const { query, emoji } of inputExamples.slice(0, 2)) {
      assert.ok(features.includes(query) && features.includes(emoji), lang)
    }
    assert.ok(["ChatGPT", "OpenAI", "Anthropic", "👻"].every(word => ai.includes(word)), lang)
    assert.doesNotMatch(JSON.stringify(post), /v?0\.1\.0|27\.3\.1|MojiMoji\.dmg/, lang)
  }
})

test("all locale sources match the product and have three offline matches for each phrase", () => {
  const pack = loadKaomojiPack()
  const faceCount = pack.faces.length - pack.faces.length % 1_000
  const emoji = new Set(load("en").entries.map(entry => entry.emoji))
  const shape = Object.keys(localize("en").strings).sort()
  const supported = readdirSync(new URL("../locales", import.meta.url)).map(file => file.slice(0, -5))
  assert.deepEqual(supported.sort(), [...locales].sort())
  for (const lang of locales) {
    const { strings: t, sample, articles, faceExamples, inputExamples, searches } = localize(lang)
    assert.deepEqual(Object.keys(t).sort(), shape, lang)
    assert.ok(Object.values(t).every(Boolean), lang)
    assert.deepEqual(Object.keys(t.guide).sort(), ["copied", "copy", "hint", "pause", "play", "resume", "select"])
    for (const [key, label] of Object.entries(t.guide)) {
      assert.ok(label.trim(), lang + " " + key)
      if (["copy", "copied", "select"].includes(key)) assert.match(label, /\{emoji\}/, lang)
    }
    assert.equal(t.hero.length, 2)
    assert.equal(t.questions.length, 10, lang)
    assert.ok(t.questions.every(pair => pair.length === 2 && pair.every(Boolean)), lang)
    assert.match(t.gifBody, /KLIPY/, lang)
    assert.doesNotMatch(t.stickersBody + t.stickersTitle, /KLIPY|GIF/, lang)
    const answers = t.questions.map(([, answer]) => answer)
    assert.ok(answers.some(answer => answer.includes("⌘/") && answer.includes("⌘,")), lang)
    assert.ok(answers.some(answer => ["KLIPY", "⌘3", "⌘4"].every(key => answer.includes(key))), lang)
    assert.equal(t.questions.at(-2)[0], t.languageQuestion)
    assert.equal(t.questions.at(-1)[0], t.kaomojiQuestion)
    assert.ok(t.questions.at(-1)[1].includes(pack.catalogSymbol), lang)
    assert.ok(t.kaomojiTitle.includes(faceCount.toLocaleString(lang)), lang)
    assert.deepEqual(faceExamples.map(item => item.query), t.kaomojiQueries, lang)
    assert.equal(faceExamples.length, 3, lang)
    assert.equal(new Set(faceExamples.map(item => item.text)).size, 3, lang)
    assert.ok(faceExamples.every(item => item.name && item.text), lang)
    for (const glyph of [...sample, ...searches.flatMap(row => row.moji), ...inputExamples.map(row => row.emoji)]) {
      assert.ok(emoji.has(glyph), lang + " " + glyph)
    }
    assert.equal(sample.length, 3, lang)
    assert.equal(new Set(sample).size, 3, lang)
    assert.ok(t.cloudTitle && t.cloudBody && t.popcorn && t.ghost, lang)
    for (const post of articles) {
      assert.ok(post.title && post.intro && post.description && post.sections.length, post.slug)
      assert.ok(post.sections.every(s => /^[a-z][a-z0-9-]*$/.test(s.id) && s.heading && s.paragraphs.length && s.paragraphs.every(Boolean)))
      assert.ok(["keys", "launch", "share"].includes(post.cover))
    }
  }
})

test("Google Search Console ownership stays at the site root and out of the sitemap", () => {
  const file = "google2e9659051dd31ae9.html"
  assert.equal(read(file), "google-site-verification: " + file)
  assert.ok(!read("sitemap.xml").includes(file))
})

test("Cloudflare Web Analytics runs once per public page on the production HTTPS origin only", async t => {
  const browser = await engines.chromium.launch()
  t.after(() => browser.close())
  const live = "https://mojimoji.dimasike.com/"
  const script = "https://static.cloudflareinsights.com/beacon.min.js"
  for (const prefix of [live, "http://mojimoji.dimasike.com/", "https://preview.dimasike.com/"]) {
    const { context, page, errors } = await visit(browser, { reducedMotion: "reduce" }, prefix)
    t.after(() => context.close())
    const beacons = []
    await page.route(script, route => {
      beacons.push(route.request().url())
      return route.fulfill({ contentType: "application/javascript", body: "" })
    })
    for (const path of ["", "ja/", "ar/blog/", "fr/" + introduction, "privacy/"]) {
      await page.goto(prefix + path)
      const tags = await page.locator("script[data-cf-beacon]").evaluateAll(tags => tags.map(tag => [
        tag.type, tag.src, JSON.parse(tag.dataset.cfBeacon).token
      ]))
      assert.equal(tags.length, prefix === live ? 1 : 0, page.url())
      if (prefix === live) {
        assert.deepEqual(tags[0].slice(0, 2), ["module", script])
        assert.match(tags[0][2], /^[a-f0-9]{32}$/)
      }
      assert.equal(beacons.splice(0).length, tags.length, page.url())
    }
    assert.deepEqual(errors, [])
    assert.match(await page.locator(".website-privacy").innerText(), /Cloudflare Web Analytics/)
  }
})

test("all published pages, language links, anchors, structured data and feeds agree", async t => {
  const browser = await engines.chromium.launch()
  t.after(() => browser.close())
  const parser = await browser.newPage()
  const html = files.filter(path => path.endsWith("index.html"))
  const xml = files.filter(path => path.endsWith(".xml"))
  const routes = html.map(path => path.slice(0, -"index.html".length))
  const pages = await parser.evaluate(documents => {
    return documents.map(text => {
      const doc = new DOMParser().parseFromString(text, "text/html")
      const attr = (selector, attribute) => doc.querySelector(selector)?.getAttribute(attribute)
      const all = selector => [...doc.querySelectorAll(selector)]
      return {
        title: doc.title, lang: doc.documentElement.lang, dir: doc.documentElement.dir,
        description: attr('meta[name="description"]', "content"),
        canonical: attr('link[rel="canonical"]', "href"),
        alternate: all("link[hreflang]").map(link => [link.hreflang, link.getAttribute("href")]),
        switcher: all(".locale a").map(link => [link.lang, link.getAttribute("href")]),
        og: Object.fromEntries(all("meta[property]").map(tag => [tag.getAttribute("property"), tag.content])),
        schema: JSON.parse(doc.querySelector('script[type="application/ld+json"]').textContent)["@graph"][1],
        questions: all(".questions details").map(item => [item.querySelector("summary").textContent, item.querySelector("p").textContent]),
        ids: all("[id]").map(element => element.id), headings: all("h1").map(element => element.textContent),
        anchors: all("a[href]").map(a => a.getAttribute("href")),
        links: all("[href],[src],[poster],[srcset]").flatMap(link =>
          ["href", "src", "data-gif", "data-gif-still", "data-sticker", "data-sticker-still", "poster", "srcset"]
            .map(name => link.getAttribute(name)).filter(Boolean)),
        feed: attr('link[type="application/atom+xml"]', "href"),
        free: all(".free").map(link => [link.textContent, link.getAttribute("href")]),
        formats: all(".formats dl div").map(row => [row.querySelector("dt").textContent, row.querySelector("dd").textContent]),
        faceExamples: all(".face-examples dl > div").map(row => ({
          query: row.querySelector("dt bdi").textContent, text: row.querySelector("dd").textContent.trim(),
          name: row.querySelector('dd bdi[dir="ltr"]').getAttribute("aria-label")
        })),
        kaomojiBody: doc.querySelector(".kaomoji > p")?.textContent,
        mediaTitle: doc.querySelector(".online h2")?.textContent,
        mediaTabs: all(".media-switch button").map(item => item.firstChild.textContent),
        mediaCredit: doc.querySelector(".credit span")?.textContent,
        features: all(".kaomoji > h2, .online > p, .cloud-copy > p, .gallery article > p").map(feature => feature.textContent),
        navigation: all(".full-nav a").map(link => link.getAttribute("href").split("#")[1]),
        faqLinks: all(".questions a").length,
        documents: all(".foot a[data-document]").map(a => [a.dataset.document, a.getAttribute("href"), a.hreflang, a.textContent]),
        close: attr(".reader button", "aria-label"),
        copy: all("main .document-copy > h2, main .document-copy > p").map(el => el.textContent),
        notices: all("main .licenses pre").map(el => el.textContent),
        articleLinks: all(".post-card").map(card => [
          card.getAttribute("href"), card.querySelector("h2").textContent.trim(), card.querySelector("p").textContent
        ]),
        author: [attr('meta[name="author"]', "content"), attr('a[rel="author"]', "href"), doc.querySelector('a[rel="author"]')?.textContent],
        date: attr("article time", "datetime"),
        byline: all(".story .byline > *").map(el => el.tagName),
        buttons: all(".queries button").map(item => item.textContent),
        terms: all(".panel .term,.popup .term").map(term => term.textContent),
        evidence: all("#comparison tbody tr").map(row => [...row.cells].map(cell => cell.textContent)),
        extras: all(".story section a, .story .method, .story-links, .story .version").length,
        cta: all("a.download").map(link => link.getAttribute("href")),
        inGuide: all(".story.guide a.download").length,
        guideText: doc.querySelector(".story.guide")?.textContent,
        clipButtons: all(".guide-clip a").map(link => [link.textContent.trim(), link.dataset.pause, link.dataset.resume]),
        clipboard: all(".copy-table").map(table => [table.dataset.copy, table.dataset.copied, table.dataset.hint, table.dataset.select]),
        examples: all(".guide-examples img, .guide-clip a").map(el => el.getAttribute("src") || el.getAttribute("href")),
        articleTitle: doc.querySelector("main h1")?.textContent,
        dependencies: all('script[src], link[rel="stylesheet"], img').map(el => el.getAttribute("src") || el.getAttribute("href")),
        providers: all(".providers li").map(item => item.textContent.trim()),
        hasEmDash: doc.documentElement.textContent.includes("\u2014"),
        leftovers: /\{\{\w+\}\}|\bundefined\b/.test(text)
      }
    })
  }, html.map(read))
  const index = new Map(routes.map((route, i) => [absolute(route), pages[i]]))
  const guideMedia = new Set()
  for (const [url, page] of index) {
    const { title, lang, canonical, description, schema, og } = page
    assert.ok(!page.leftovers && description && title.includes("Moji Moji"), url)
    assert.equal(page.hasEmDash, false, url)
    assert.equal(page.headings.length, 1, url)
    assert.equal(page.articleTitle, page.headings[0], url)
    assert.ok(page.dependencies.every(link => new URL(link, url).href.startsWith(base.href)), url)
    const downloads = url === absolute(folder(lang)) ? 2 : 1
    assert.deepEqual(page.cta, Array(downloads).fill(download), url)
    assert.deepEqual(page.navigation, ["compare", "shortcut", "languages", "reactions", "ai", "features", "faq"])
    assert.equal(new Set(page.ids).size, page.ids.length)
    assert.equal(page.dir, lang === "ar" ? "rtl" : "ltr")
    assert.equal(canonical, url)
    assert.equal(og["og:url"], url)
    assert.equal(og["og:title"], title)
    assert.equal(og["og:description"], description)
    assert.equal(schema.url, url)
    assert.equal(schema.inLanguage, lang)
    assert.equal(schema.description, description)
    const { strings, searches, inputExamples, faceExamples, articles } = localize(lang)
    const document = documents.find(doc => url === absolute(doc.path))
    assert.deepEqual(page.documents.map(([id, link, ...labels]) => [id, new URL(link, url).href, ...labels]),
      documents.map(doc => [doc.id, absolute(doc.path), "en", strings[doc.label]]), url)
    assert.equal(page.close, strings.close)
    const image = og["og:image"]
    assert.ok(image.startsWith(base.href))
    const thumbnail = readFileSync(new URL(image.slice(base.href.length), build))
    const type = image.endsWith(".jpg") ? "image/jpeg" : "image/png"
    assert.equal(og["og:image:type"], type)
    const dimensions = await parser.evaluate(async src => {
      const img = new Image()
      img.src = src
      await img.decode()
      return [img.naturalWidth, img.naturalHeight]
    }, "data:" + type + ";base64," + thumbnail.toString("base64"))
    assert.deepEqual(dimensions, [1200, 630], url)
    assert.equal(new URL(page.feed, url).href, absolute(folder(lang) + "blog/feed.xml"))
    const homepage = url === absolute(folder(lang))
    assert.equal(og["og:video"], homepage ? absolute("assets/share.mp4") : undefined, url)
    if (homepage) {
      assert.equal(og["og:video:type"], "video/mp4")
      assert.equal(og["og:video:width"], "1200")
      assert.equal(og["og:video:height"], "630")
      assert.equal(schema.mainEntity["@type"], "SoftwareApplication")
      assert.equal(page.description, strings.description, lang)
      assert.equal(page.faqLinks, 0, url)
      assert.deepEqual(page.questions, strings.questions, lang)
      assert.deepEqual(page.providers, ["ChatGPT", "OpenAI API", "Anthropic API"])
      const [kaomoji, online, ...remaining] = page.features
      assert.deepEqual(schema.mainEntity.featureList,
        [strings.languagesTitle, strings.shortcutHint, kaomoji, `${page.mediaTitle} ${online}`, ...remaining])
      assert.deepEqual(page.free, [[strings.free, repo], [strings.free, repo]])
      assert.equal(schema.mainEntity.isAccessibleForFree, true)
      assert.deepEqual(schema.mainEntity.offers, { "@type": "Offer", price: 0, priceCurrency: "USD", url: download })
      assert.deepEqual(page.buttons, searches.map(row => row.query), lang)
      assert.deepEqual(page.terms, Array(3).fill(searches[0].query), lang)
      assert.deepEqual(page.formats, inputExamples.map(({ query, emoji }) => [query, emoji]), lang)
      assert.deepEqual(page.faceExamples, faceExamples, lang)
      assert.equal(page.kaomojiBody, strings.kaomojiBody, lang)
      assert.equal(page.mediaTitle, strings.gifTitle, lang)
      assert.deepEqual(page.mediaTabs, [strings.gifsTab, strings.stickersTab], lang)
      assert.equal(page.mediaCredit, "Powered by KLIPY", lang)
      assert.deepEqual(page.features, [strings.kaomojiTitle, strings.gifBody, strings.cloudBody, strings.selectionBody,
        strings.formatsBody, strings.tonesBody, strings.stickersBody, strings.collectionBody, strings.imageBody])
      assert.equal(schema.mainEntity.license, absolute("licenses/"))
      assert.equal(schema.mainEntity.downloadUrl, download)
      assert.deepEqual(schema.hasPart.mainEntity.map(q => [q.name, q.acceptedAnswer.text]), page.questions)
    } else if (document) {
      assert.equal(lang, "en")
      assert.equal(page.articleTitle, document.title)
      assert.equal(page.description, document.description)
      assert.ok(page.copy.length && !schema.mainEntity, url)
      if (document.id === "licenses") {
        const sources = readdirSync(new URL("../../dictionary/licenses/", import.meta.url)).filter(file => file.endsWith(".txt")).sort()
        assert.deepEqual(page.notices, [
          read("../../LICENSE").trim(),
          read("../../dictionary/NOTICE").trim(),
          ...sources.map(file => read("../../dictionary/licenses/" + file).trim()),
          read("../../app/Resources/Sentry-LICENSE.txt").trim(),
          read("../../app/Resources/Sparkle-LICENSE.txt").trim(),
          read("../assets/octicons-license.txt").trim(),
          read("../assets/reaction-credits.txt").trim()
        ])
        assert.ok(page.notices.every(copy => read("notices.txt").includes(copy)))
      } else {
        const original = read("../../app/Resources/" + markdown[document.id])
          .replaceAll("**", "").replace(/\[([^\]]+)\]\([^)]+\)/g, "$1")
        assert.deepEqual(page.copy, original.trim().split("\n\n"), url)
      }
      assert.equal(schema.breadcrumb.itemListElement.at(-1).item, url)
    } else if (og["og:type"] === "article") {
      assert.equal(schema.mainEntity["@type"], "BlogPosting")
      assert.equal(schema.mainEntity.headline, page.headings[0])
      assert.equal(schema.mainEntity.image, image)
      const story = schema.mainEntity
      assert.equal(story.url, url)
      assert.equal(story.description, description)
      assert.equal(story.inLanguage, lang)
      assert.equal(story.datePublished, page.date)
      assert.equal(og["article:published_time"], page.date)
      assert.deepEqual(page.author, [story.author.name, story.author.url, story.author.name])
      const article = articles.find(item => url === absolute(folder(lang) + item.path))
      assert.equal(article.date, page.date)
      if (article.card) assert.equal(image, url + "share.jpg")
      if (article.subject) {
        assert.equal(page.inGuide, 1, url)
        assert.doesNotMatch(page.guideText, /\*\*|\]\(|!\[|\bguide:\d+/, url)
        assert.deepEqual(article.translations, locales, url)
        const { play, pause, resume, copy, copied, hint, select } = strings.guide
        for (const labels of page.clipButtons) assert.deepEqual(labels, [play, pause, resume], url)
        assert.equal(Boolean(page.clipboard.length), Boolean(article.copy), url)
        for (const labels of page.clipboard) assert.deepEqual(labels, [copy, copied, hint, select], url)
        assert.ok(!page.ids.includes("requirements"), url)
        for (const file of page.examples) {
          assert.match(file, /^examples\/[a-z0-9-]+\.(webp|mp4)$/, url)
          guideMedia.add(folder(lang) + article.path + file)
        }
      }
      assert.ok(Date.parse(article.date) <= Date.now())
      assert.deepEqual(story.about, article.subject ? { "@type": "Thing", name: article.subject } : { "@id": absolute(folder(lang) + "#app") })
      assert.equal(story.isPartOf["@id"], absolute(folder(lang) + "blog/#blog"))
      assert.equal(story.mainEntityOfPage["@id"], schema["@id"])
      assert.equal(schema.breadcrumb.itemListElement.at(-1).item, url)
      if (url === absolute(folder(lang) + introduction)) {
        assert.deepEqual(page.byline, ["A", "TIME"])
        assert.equal(page.extras, 0, url)
        const first = hits => hits.slice(0, 3).join("") || strings.empty
        assert.deepEqual(page.evidence, searches.map(row => [row.query, first(row.apple), first(row.moji)]))
      }
    } else {
      assert.equal(schema["@type"], "CollectionPage")
      assert.equal(schema.mainEntity["@type"], "Blog")
      assert.deepEqual(page.articleLinks.map(([a, ...copy]) => [new URL(a, url).href, ...copy]),
        articles.map(post => [absolute(folder(lang) + post.path), post.title, post.description]), url)
      assert.deepEqual(schema.mainEntity.blogPost, page.articleLinks.map(([href]) =>
        index.get(new URL(href, url).href).schema.mainEntity), url)
    }
    const route = url.slice(absolute(folder(lang)).length)
    const translations = locales.filter(code => index.has(absolute(folder(code) + route)))
    const alternate = translations.map(code => [hreflang(code), absolute(folder(code) + route)])
    assert.deepEqual(page.alternate, [...alternate, ["x-default", absolute(route)]], url)
    assert.deepEqual(page.switcher.map(([code, link]) => [hreflang(code), new URL(link, url).href]), alternate.length > 1 ? alternate : [], url)
    for (const link of page.links) {
      const target = new URL(link, url)
      if (target.protocol === "mailto:" && document) continue
      assert.equal(target.protocol, "https:")
      if (target.origin !== base.origin) continue
      assert.ok(target.href.startsWith(base.href), url + " → " + link)
      const fragment = target.hash.slice(1)
      target.hash = ""
      const path = target.href.slice(base.href.length)
      assert.ok(index.has(target.href) || (path && files.includes(path)), url + " → " + link)
      if (fragment) assert.ok(index.get(target.href)?.ids.includes(fragment), url + " → " + link)
    }
  }
  const reachable = new Set([base.href])
  for (const url of reachable) {
    for (const href of index.get(url).anchors) {
      const link = new URL(href, url)
      link.hash = ""
      if (index.has(link.href)) reachable.add(link.href)
    }
  }
  assert.equal(reachable.size, index.size)
  assert.equal(xml.length, locales.length + 1)
  for (const file of xml) {
    const info = await parser.evaluate(text => {
      const doc = new DOMParser().parseFromString(text, "application/xml")
      if (doc.querySelector("parsererror")) throw new Error(doc.documentElement.textContent)
      return {
        entries: [...doc.querySelectorAll("entry")].map(node => ["id", "title", "summary", "published"].map(tag => node.querySelector(tag)?.textContent)),
        urls: [...doc.querySelectorAll("loc,entry id")].map(node => node.textContent),
        self: doc.querySelector('link[rel="self"]')?.getAttribute("href")
      }
    }, read(file))
    if (file === "sitemap.xml") {
      assert.deepEqual(info.urls.sort(), [...index.keys()].sort())
    } else {
      assert.equal(info.self, absolute(file))
      for (const [id, title, summary, published] of info.entries) {
        const post = index.get(id)
        assert.equal(post.articleTitle, title, file)
        assert.equal(post.description, summary, file)
        assert.equal(published, post.date, file)
      }
      const directory = info.self.slice(0, -"feed.xml".length)
      assert.deepEqual(info.urls.sort(), [...index.keys()].filter(u => u.startsWith(directory) && u !== directory).sort())
    }
  }
  assert.ok(read("robots.txt").includes("Sitemap: " + absolute("sitemap.xml")))
  assert.ok(read("404.html").includes("noindex"))
  assert.ok(existsSync(new URL(".nojekyll", build)))
  for (const file of ["../../LICENSE", "../../dictionary/build/NOTICES.txt", "../../app/Resources/Sentry-LICENSE.txt",
    "../../app/Resources/Sparkle-LICENSE.txt", "../assets/octicons-license.txt"]) {
    assert.ok(read("notices.txt").includes(read(file).trim()), file)
  }
  assert.match(read("notices.txt"), /GitHub Octicons\s+MIT License/)
  assert.ok(!files.some(path => /emoji\.webp|stickers\.webp|wordmark\.js|^directions\//.test(path)))
  const mediaFiles = files.filter(path => path.includes("/examples/") || /\.(mp4|webm)$/.test(path))
  assert.deepEqual(mediaFiles.sort(), ["assets/share.mp4", ...guideMedia].sort())
  assert.ok(!files.some(path => /studio\/(turn|typing|comparison|pickers|selection|tones|laptop|small|ribbon)/.test(path)))
  assert.ok(!files.some(path => /^(dictionary\/|search-worker\.js|picker\.js)|\.bin$/.test(path)))
  const media = [["icon.webp", 35000], ["categories.webp", 20000], ["genmoji.png", 3000]]
  for (const [file, maximum] of media) {
    assert.ok(statSync(new URL("assets/studio/" + file, build)).size < maximum, file)
  }
  t.diagnostic(index.size + " crawlable pages and " + xml.length + " XML documents")
})

test("each language has five distinct Apple misses, a single word and local dictionary results", () => {
  const { searches, strings } = localize("en")
  const english = new Set(searches.map(row => row.query))
  for (const lang of locales) {
    const { searches: examples, inputExamples } = localize(lang)
    assert.equal(examples.length, 5, lang)
    assert.equal(new Set(examples.map(row => row.query)).size, 5, lang)
    assert.equal(new Set(examples.map(row => row.moji[0])).size, 5, lang)
    assert.match(examples[2].query, /^[\p{L}\p{M}\u200c\u200d]+$/u, lang)
    for (const { query, reply, apple, moji } of examples) {
      assert.ok(query.trim() && reply.trim(), lang)
      if (lang !== "en") assert.ok(!english.has(query), lang)
      assert.deepEqual(apple, [], lang + " " + query)
      assert.ok(moji.length >= 3 && moji.length <= 20, lang + " " + query)
    }
    if (lang !== "en") assert.notEqual(inputExamples[0].query, strings.typo, lang)
    assert.deepEqual(inputExamples.slice(1).map(row => row.emoji), ["🔥", "😎"], lang)
  }
  assert.deepEqual(searches.map(({ query, apple, moji }) => [query, apple.length, moji[0]]), [
    ["nailed it", 0, "🎯"], ["movie night", 0, "🍿"], ["sleepyhead", 0, "😴"],
    ["need coffee", 0, "☕"], ["get well soon", 0, "❤️‍🩹"]
  ])
})
